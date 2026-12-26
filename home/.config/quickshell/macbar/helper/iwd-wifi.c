/* iwd-wifi: Wi-Fi for the Quickshell bar, straight to iwd over D-Bus.
 *   iwd-wifi list | scan        one JSON line: {"powered","state","nets":[{path,ssid,sec,bars,on,known,auto}]}
 *   iwd-wifi connect PATH       prints "ask" when iwd wants the password, which is then read as one line
 *   iwd-wifi hidden NAME        from stdin (never on the command line, where ps would show it);
 *                               ends with "ok" or "error NAME"
 *   iwd-wifi forget PATH | disconnect
 *   iwd-wifi auto PATH on|off   join this known network by itself, or not */
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <systemd/sd-bus.h>
#include <systemd/sd-event.h>
#include <time.h>

#define IWD "net.connman.iwd"
enum { MAX = 256 };

static sd_bus *bus;
static struct net { char path[256], ssid[128], sec[16], known[256]; int on, dbm; } net[MAX];
static struct known { char path[256]; int autoc; } knw[MAX];
static int nnet, nknw, order[MAX], norder;
static char station[128], state[32];
static int powered;
static sd_bus_message *asked;   /* the password request that waits for an answer */

static void jstr(const char *s) {
	putchar('"');
	for (; *s; s++) {
		unsigned char c = *s;
		if (c == '"' || c == '\\') printf("\\%c", c);
		else if (c < 0x20) printf("\\u%04x", c);
		else putchar(c);
	}
	putchar('"');
}

/* every object of iwd: {path: {interface: {property: value}}} */
static int objects(void) {
	sd_bus_message *m = NULL;
	const char *path, *iface, *prop, *type, *s;
	int b;

	if (sd_bus_call_method(bus, IWD, "/", "org.freedesktop.DBus.ObjectManager", "GetManagedObjects", NULL, &m, "") < 0)
		return -1;
	sd_bus_message_enter_container(m, 'a', "{oa{sa{sv}}}");
	while (sd_bus_message_enter_container(m, 'e', "oa{sa{sv}}") > 0) {
		sd_bus_message_read(m, "o", &path);
		sd_bus_message_enter_container(m, 'a', "{sa{sv}}");
		while (sd_bus_message_enter_container(m, 'e', "sa{sv}") > 0) {
			sd_bus_message_read(m, "s", &iface);
			struct net *n = NULL;
			if (!strcmp(iface, IWD ".Network") && nnet < MAX)
				snprintf((n = &net[nnet++])->path, sizeof n->path, "%s", path);
			struct known *k = NULL;
			if (!strcmp(iface, IWD ".KnownNetwork") && nknw < MAX)
				snprintf((k = &knw[nknw++])->path, sizeof k->path, "%s", path);
			int dev = !strcmp(iface, IWD ".Device"), sta = !strcmp(iface, IWD ".Station");
			if (dev && !station[0]) snprintf(station, sizeof station, "%s", path);
			sd_bus_message_enter_container(m, 'a', "{sv}");
			while (sd_bus_message_enter_container(m, 'e', "sv") > 0) {
				sd_bus_message_read(m, "s", &prop);
				sd_bus_message_peek_type(m, NULL, &type);
				if ((n || sta) && (!strcmp(type, "s") || !strcmp(type, "o"))) {
					sd_bus_message_read(m, "v", type, &s);
					if (n && !strcmp(prop, "Name")) snprintf(n->ssid, sizeof n->ssid, "%s", s);
					if (n && !strcmp(prop, "Type")) snprintf(n->sec, sizeof n->sec, "%s", s);
					if (n && !strcmp(prop, "KnownNetwork")) snprintf(n->known, sizeof n->known, "%s", s);
					if (sta && !strcmp(prop, "State")) snprintf(state, sizeof state, "%s", s);
				} else if ((n || dev || k) && !strcmp(type, "b")) {
					sd_bus_message_read(m, "v", type, &b);
					if (n && !strcmp(prop, "Connected")) n->on = b;
					if (dev && !strcmp(prop, "Powered")) powered = b;
					if (k && !strcmp(prop, "AutoConnect")) k->autoc = b;
				} else
					sd_bus_message_skip(m, "v");
				sd_bus_message_exit_container(m);
			}
			sd_bus_message_exit_container(m);
			sd_bus_message_exit_container(m);
		}
		sd_bus_message_exit_container(m);
		sd_bus_message_exit_container(m);
	}
	sd_bus_message_unref(m);
	return 0;
}

static struct net *find(const char *path) {
	for (int i = 0; i < nnet; i++) if (!strcmp(net[i].path, path)) return &net[i];
	return NULL;
}

static int joins(const struct net *n) {
	for (int i = 0; i < nknw; i++) if (!strcmp(knw[i].path, n->known)) return knw[i].autoc;
	return 0;
}

static int list(void) {
	sd_bus_message *m = NULL;
	const char *path;
	int16_t dbm;

	if (objects() < 0) { puts("{\"powered\":false,\"state\":\"\",\"nets\":[]}"); return 1; }
	if (sd_bus_call_method(bus, IWD, station, IWD ".Station", "GetOrderedNetworks", NULL, &m, "") >= 0) {
		sd_bus_message_enter_container(m, 'a', "(on)");
		while (sd_bus_message_read(m, "(on)", &path, &dbm) > 0) {
			struct net *n = find(path);
			if (n && norder < MAX) { n->dbm = dbm / 100; order[norder++] = n - net; }
		}
		sd_bus_message_unref(m);
	}
	printf("{\"powered\":%s,\"state\":", powered ? "true" : "false"); jstr(state);
	printf(",\"nets\":[");
	for (int i = 0; i < norder; i++) {
		struct net *n = &net[order[i]];
		printf("%s{\"path\":", i ? "," : ""); jstr(n->path);
		printf(",\"ssid\":"); jstr(n->ssid);
		printf(",\"sec\":"); jstr(n->sec);
		printf(",\"bars\":%d,\"on\":%s,\"known\":%s,\"auto\":%s}", n->dbm >= -60 ? 4 : n->dbm >= -67 ? 3 : n->dbm >= -75 ? 2 : 1,
			n->on ? "true" : "false", n->known[0] ? "true" : "false", joins(n) ? "true" : "false");
	}
	puts("]}");
	return 0;
}

/* ---- agent: iwd asks it for passwords ---- */
static int on_ask(sd_bus_message *m, void *d, sd_bus_error *e) {
	(void)d; (void)e;
	asked = sd_bus_message_ref(m);
	puts("ask"); fflush(stdout);
	return 1;   /* answered later, by on_line() */
}
static int on_cancel(sd_bus_message *m, void *d, sd_bus_error *e) {
	(void)d; (void)e;
	if (asked) asked = sd_bus_message_unref(asked);
	return sd_bus_reply_method_return(m, "");
}
static const sd_bus_vtable agent[] = {
	SD_BUS_VTABLE_START(0),
	SD_BUS_METHOD("Release", "", "", on_cancel, SD_BUS_VTABLE_UNPRIVILEGED),
	SD_BUS_METHOD("RequestPassphrase", "o", "s", on_ask, SD_BUS_VTABLE_UNPRIVILEGED),
	SD_BUS_METHOD("RequestPrivateKeyPassphrase", "o", "s", on_ask, SD_BUS_VTABLE_UNPRIVILEGED),
	SD_BUS_METHOD("Cancel", "s", "", on_cancel, SD_BUS_VTABLE_UNPRIVILEGED),
	SD_BUS_VTABLE_END
};

static int on_line(sd_event_source *src, int fd, uint32_t ev, void *d) {
	(void)src; (void)fd; (void)ev; (void)d;
	char line[512];
	int got = !!fgets(line, sizeof line, stdin);
	if (got) line[strcspn(line, "\n")] = 0;
	if (asked) {
		if (got) sd_bus_reply_method_return(asked, "s", line);
		else sd_bus_reply_method_errorf(asked, IWD ".Agent.Error.Canceled", "Canceled");
		asked = sd_bus_message_unref(asked);
	}
	explicit_bzero(line, sizeof line);
	if (!got) sd_event_source_set_enabled(src, SD_EVENT_OFF);
	return 0;
}

static int on_done(sd_bus_message *m, void *d, sd_bus_error *e) {
	(void)e;
	const sd_bus_error *err = sd_bus_message_get_error(m);
	if (err) {
		const char *dot = strrchr(err->name, '.');
		printf("error %s\n", dot ? dot + 1 : err->name);
	} else puts("ok");
	fflush(stdout);
	return sd_event_exit(d, err ? 1 : 0);
}

static int join(const char *path, const char *hidden) {
	sd_event *ev = NULL;
	int r;

	if (objects() < 0) { puts("error NoIwd"); return 1; }
	sd_event_default(&ev);
	sd_bus_attach_event(bus, ev, 0);
	sd_bus_add_object_vtable(bus, NULL, "/agent", IWD ".Agent", agent, NULL);
	if (sd_bus_call_method(bus, IWD, "/net/connman/iwd", IWD ".AgentManager", "RegisterAgent", NULL, NULL, "o", "/agent") < 0) {
		puts("error NoAgent"); return 1;
	}
	setvbuf(stdin, NULL, _IONBF, 0);
	sd_event_add_io(ev, NULL, 0, 1 /* EPOLLIN */, on_line, NULL);
	r = hidden
		? sd_bus_call_method_async(bus, NULL, IWD, station, IWD ".Station", "ConnectHiddenNetwork", on_done, ev, "s", hidden)
		: sd_bus_call_method_async(bus, NULL, IWD, path, IWD ".Network", "Connect", on_done, ev, "");
	if (r < 0) { puts("error Failed"); return 1; }
	/* no limit of 25 s: the password takes as long as it takes */
	return sd_event_loop(ev);
}

int main(int argc, char **argv) {
	const char *cmd = argc > 1 ? argv[1] : "list", *arg = argc > 2 ? argv[2] : NULL;

	if (sd_bus_open_system(&bus) < 0) { puts("error NoBus"); return 1; }
	sd_bus_set_method_call_timeout(bus, 180 * 1000000ULL);
	if (!strcmp(cmd, "list")) return list();
	if (!strcmp(cmd, "connect") && arg) return join(arg, NULL);
	if (!strcmp(cmd, "hidden") && arg) return join(NULL, arg);
	if (objects() < 0) return 1;
	if (!strcmp(cmd, "scan")) {
		int busy = 1;
		sd_bus_call_method(bus, IWD, station, IWD ".Station", "Scan", NULL, NULL, "");
		for (int i = 0; i < 40 && busy; i++) {
			struct timespec t = { 0, 200000000 };
			nanosleep(&t, NULL);
			if (sd_bus_get_property_trivial(bus, IWD, station, IWD ".Station", "Scanning", NULL, 'b', &busy) < 0) break;
		}
		nnet = nknw = 0;
		return list();
	}
	if (!strcmp(cmd, "disconnect"))
		return sd_bus_call_method(bus, IWD, station, IWD ".Station", "Disconnect", NULL, NULL, "") < 0;
	if (!strcmp(cmd, "forget") && arg) {
		struct net *n = find(arg);
		return !n || !n->known[0] || sd_bus_call_method(bus, IWD, n->known, IWD ".KnownNetwork", "Forget", NULL, NULL, "") < 0;
	}
	if (!strcmp(cmd, "auto") && arg && argc > 3) {
		struct net *n = find(arg);
		return !n || !n->known[0] || sd_bus_set_property(bus, IWD, n->known, IWD ".KnownNetwork", "AutoConnect", NULL, "b", !strcmp(argv[3], "on")) < 0;
	}
	fprintf(stderr, "usage: iwd-wifi list|scan|connect PATH|hidden NAME|forget PATH|disconnect|auto PATH on|off\n");
	return 2;
}
