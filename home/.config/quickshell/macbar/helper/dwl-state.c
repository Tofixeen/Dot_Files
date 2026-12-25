/* dwl-state: prints dwl's state (dwl-ipc-unstable-v2) as one JSON line per
 * change, for the Quickshell bar. Reads commands on stdin:
 *   view MASK | toggleview MASK | clienttag MASK | layout INDEX or SYMBOL
 *   look      prints {"look":[...]}: how bright the screen is, 0-255, in 48x27 cells,
 *             so the glass panels can choose light or dark glass (Theme.qml)
 * "dwl-state geometry" prints the focused window as "X,Y WxH" (for grim -g) and exits.
 * Event-driven: blocks in poll() and never wakes on its own. */
#define _GNU_SOURCE
#include <poll.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/mman.h>
#include <unistd.h>
#include <wayland-client.h>
#include "dwl-ipc-unstable-v2-client-protocol.h"
#include "wlr-screencopy-unstable-v1-client-protocol.h"

enum { LW = 48, LH = 27 };

static struct zdwl_ipc_manager_v2 *mgr;
static struct wl_output *out;
static struct zdwl_ipc_output_v2 *ipc;
static char names[32][32];   /* symbols of dwl's layouts, in its order */
static unsigned nnames;
static unsigned ntags, tstate[32], tclients[32], tfocus[32], lay;
static char title[512], appid[128], sym[32];
static unsigned active, fullscreen, floating;
static int quiet, gx, gy, gw, gh;
static struct wl_shm *shm;
static struct zwlr_screencopy_manager_v1 *shot;
static struct { struct zwlr_screencopy_frame_v1 *f; struct wl_buffer *b; uint8_t *px; size_t size; uint32_t w, h, stride, flip; } cap;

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

static void o_toggle(void *d, struct zdwl_ipc_output_v2 *o) { (void)d; (void)o; }
static void o_active(void *d, struct zdwl_ipc_output_v2 *o, uint32_t a) { (void)d; (void)o; active = a; }
static void o_tag(void *d, struct zdwl_ipc_output_v2 *o, uint32_t t, uint32_t s, uint32_t c, uint32_t f) {
	(void)d; (void)o;
	if (t < 32) { tstate[t] = s; tclients[t] = c; tfocus[t] = f; }
}
static void o_layout(void *d, struct zdwl_ipc_output_v2 *o, uint32_t l) { (void)d; (void)o; lay = l; }
static void o_title(void *d, struct zdwl_ipc_output_v2 *o, const char *t) { (void)d; (void)o; snprintf(title, sizeof title, "%s", t); }
static void o_appid(void *d, struct zdwl_ipc_output_v2 *o, const char *a) { (void)d; (void)o; snprintf(appid, sizeof appid, "%s", a); }
static void o_sym(void *d, struct zdwl_ipc_output_v2 *o, const char *l) { (void)d; (void)o; snprintf(sym, sizeof sym, "%s", l); }
static void o_fs(void *d, struct zdwl_ipc_output_v2 *o, uint32_t f) { (void)d; (void)o; fullscreen = f; }
static void o_fl(void *d, struct zdwl_ipc_output_v2 *o, uint32_t f) { (void)d; (void)o; floating = f; }
static void o_geo(void *d, struct zdwl_ipc_output_v2 *o, int32_t x, int32_t y, int32_t w, int32_t h) { (void)d; (void)o; gx = x; gy = y; gw = w; gh = h; }
static void o_frame(void *d, struct zdwl_ipc_output_v2 *o) {
	(void)d; (void)o;
	if (quiet) return;
	printf("{\"tags\":[");
	for (unsigned i = 0; i < ntags && i < 32; i++)
		printf("%s{\"s\":%u,\"c\":%u,\"f\":%u}", i ? "," : "", tstate[i], tclients[i], tfocus[i]);
	printf("],\"layout\":%u,\"symbol\":", lay); jstr(sym);
	printf(",\"title\":"); jstr(title);
	printf(",\"appid\":"); jstr(appid);
	printf(",\"fullscreen\":%u,\"floating\":%u}\n", fullscreen, floating);
	fflush(stdout);
}
static const struct zdwl_ipc_output_v2_listener olis = {
	.toggle_visibility = o_toggle, .active = o_active, .tag = o_tag, .layout = o_layout,
	.title = o_title, .appid = o_appid, .layout_symbol = o_sym, .frame = o_frame,
	.fullscreen = o_fs, .floating = o_fl, .focused_geometry = o_geo,
};

static void m_tags(void *d, struct zdwl_ipc_manager_v2 *m, uint32_t n) { (void)d; (void)m; ntags = n; }
static void m_layout(void *d, struct zdwl_ipc_manager_v2 *m, const char *n) {
	(void)d; (void)m;
	if (nnames < 32) snprintf(names[nnames++], sizeof names[0], "%s", n);
}
static const struct zdwl_ipc_manager_v2_listener mlis = { .tags = m_tags, .layout = m_layout };

static void cap_end(void) {
	if (cap.px) munmap(cap.px, cap.size);
	if (cap.b) wl_buffer_destroy(cap.b);
	if (cap.f) zwlr_screencopy_frame_v1_destroy(cap.f);
	memset(&cap, 0, sizeof cap);
}
static void f_buffer(void *d, struct zwlr_screencopy_frame_v1 *f, uint32_t fmt, uint32_t w, uint32_t h, uint32_t stride) {
	(void)d;
	int fd = memfd_create("look", MFD_CLOEXEC);
	cap.w = w; cap.h = h; cap.stride = stride; cap.size = (size_t)stride * h;
	if (fd < 0 || stride / w != 4 || ftruncate(fd, cap.size) < 0
			|| (cap.px = mmap(NULL, cap.size, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0)) == MAP_FAILED) {
		cap.px = NULL; if (fd >= 0) close(fd); cap_end(); return;
	}
	struct wl_shm_pool *p = wl_shm_create_pool(shm, fd, cap.size);
	cap.b = wl_shm_pool_create_buffer(p, 0, w, h, stride, fmt);
	wl_shm_pool_destroy(p); close(fd);
	zwlr_screencopy_frame_v1_copy(f, cap.b);
}
static void f_flags(void *d, struct zwlr_screencopy_frame_v1 *f, uint32_t flags) { (void)d; (void)f; cap.flip = flags & 1; }
static void f_ready(void *d, struct zwlr_screencopy_frame_v1 *f, uint32_t a, uint32_t b, uint32_t c) {
	(void)d; (void)f; (void)a; (void)b; (void)c;
	printf("{\"look\":[");
	for (uint32_t r = 0; r < LH; r++) for (uint32_t q = 0; q < LW; q++) {
		uint32_t row = cap.flip ? LH - 1 - r : r, sum = 0, n = 0;
		for (uint32_t y = row * cap.h / LH; y < (row + 1) * cap.h / LH; y += 5)
			for (uint32_t x = q * cap.w / LW; x < (q + 1) * cap.w / LW; x += 5, n++) {
				const uint8_t *p = cap.px + y * cap.stride + x * 4;
				sum += (p[0] + 2 * p[1] + p[2]) / 4;   /* red and blue count the same: works for both orders */
			}
		printf("%s%u", r || q ? "," : "", n ? sum / n : 0);
	}
	printf("]}\n"); fflush(stdout);
	cap_end();
}
static void f_failed(void *d, struct zwlr_screencopy_frame_v1 *f) { (void)d; (void)f; cap_end(); }
static const struct zwlr_screencopy_frame_v1_listener flis = { .buffer = f_buffer, .flags = f_flags, .ready = f_ready, .failed = f_failed };
static void look(void) {
	if (!shot || !shm || cap.f) return;
	cap.f = zwlr_screencopy_manager_v1_capture_output(shot, 0, out);
	zwlr_screencopy_frame_v1_add_listener(cap.f, &flis, NULL);
}

static void reg_global(void *d, struct wl_registry *r, uint32_t name, const char *iface, uint32_t v) {
	(void)d;
	if (!strcmp(iface, zdwl_ipc_manager_v2_interface.name)) {
		mgr = wl_registry_bind(r, name, &zdwl_ipc_manager_v2_interface, v < 2 ? v : 2);
		zdwl_ipc_manager_v2_add_listener(mgr, &mlis, NULL);
	} else if (!strcmp(iface, wl_output_interface.name) && !out) {
		out = wl_registry_bind(r, name, &wl_output_interface, 1);
	} else if (!strcmp(iface, wl_shm_interface.name)) {
		shm = wl_registry_bind(r, name, &wl_shm_interface, 1);
	} else if (!strcmp(iface, zwlr_screencopy_manager_v1_interface.name)) {
		shot = wl_registry_bind(r, name, &zwlr_screencopy_manager_v1_interface, 1);
	}
}
static void reg_remove(void *d, struct wl_registry *r, uint32_t n) { (void)d; (void)r; (void)n; }
static const struct wl_registry_listener rlis = { reg_global, reg_remove };

int main(int argc, char **argv) {
	quiet = argc > 1 && !strcmp(argv[1], "geometry");
	struct wl_display *dpy = wl_display_connect(NULL);
	if (!dpy) { fprintf(stderr, "dwl-state: no wayland display\n"); return 1; }
	struct wl_registry *reg = wl_display_get_registry(dpy);
	wl_registry_add_listener(reg, &rlis, NULL);
	wl_display_roundtrip(dpy);
	if (!mgr || !out) { fprintf(stderr, "dwl-state: compositor lacks dwl-ipc\n"); return 1; }
	wl_display_roundtrip(dpy);
	ipc = zdwl_ipc_manager_v2_get_output(mgr, out);
	zdwl_ipc_output_v2_add_listener(ipc, &olis, NULL);
	if (quiet) {
		wl_display_roundtrip(dpy);
		if (gw <= 0 || gh <= 0) return 1;   /* no focused window */
		printf("%d,%d %dx%d\n", gx, gy, gw, gh);
		return 0;
	}
	wl_display_flush(dpy);

	struct pollfd p[2] = { { wl_display_get_fd(dpy), POLLIN, 0 }, { 0, POLLIN, 0 } };
	char line[128];
	size_t len = 0;
	for (;;) {
		while (wl_display_prepare_read(dpy) != 0) wl_display_dispatch_pending(dpy);
		wl_display_flush(dpy);
		if (poll(p, p[1].fd < 0 ? 1 : 2, -1) < 0) { wl_display_cancel_read(dpy); continue; }
		if (p[0].revents & POLLIN) wl_display_read_events(dpy); else wl_display_cancel_read(dpy);
		if (p[0].revents & (POLLERR | POLLHUP)) return 0;
		wl_display_dispatch_pending(dpy);
		if (p[1].fd >= 0 && p[1].revents & (POLLIN | POLLHUP)) {
			ssize_t n = read(0, line + len, sizeof line - 1 - len);
			if (n <= 0) { p[1].fd = -1; continue; }   /* stdin closed: keep printing */
			len += n; line[len] = 0;
			char *nl;
			while ((nl = strchr(line, '\n'))) {
				*nl = 0;
				unsigned v;
				if (sscanf(line, "view %u", &v) == 1) zdwl_ipc_output_v2_set_tags(ipc, v, 0);
				else if (sscanf(line, "toggleview %u", &v) == 1) zdwl_ipc_output_v2_set_tags(ipc, v, 1);
				else if (sscanf(line, "clienttag %u", &v) == 1) zdwl_ipc_output_v2_set_client_tags(ipc, 0, v);
				else if (sscanf(line, "layout %u", &v) == 1) zdwl_ipc_output_v2_set_layout(ipc, v);
				else if (!strncmp(line, "layout ", 7)) {
					for (v = 0; v < nnames; v++)
						if (!strcmp(names[v], line + 7)) { zdwl_ipc_output_v2_set_layout(ipc, v); break; }
				}
				else if (!strcmp(line, "look")) look();
				len -= nl + 1 - line; memmove(line, nl + 1, len + 1);
			}
			if (len >= sizeof line - 1) len = 0;
		}
	}
}
