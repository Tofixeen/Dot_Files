/* dwl-cyclelayout: switch the active monitor to the next (or previous with -p) layout via dwl-ipc-v2. */
#include <stdio.h>
#include <string.h>
#include <wayland-client.h>
#include "ipc.h"

#define MAXO 16
static struct zdwl_ipc_manager_v2 *mgr;
static struct wl_output *outs[MAXO]; static int nouts;
static struct { struct zdwl_ipc_output_v2 *o; int active; int layout; } io[MAXO];
static int nlayouts;

static void m_tags(void *d, struct zdwl_ipc_manager_v2 *m, uint32_t n) {}
static void m_layout(void *d, struct zdwl_ipc_manager_v2 *m, const char *n) { nlayouts++; }
static const struct zdwl_ipc_manager_v2_listener mlis = { m_tags, m_layout };

static void o_toggle(void *d, struct zdwl_ipc_output_v2 *o) {}
static void o_active(void *d, struct zdwl_ipc_output_v2 *o, uint32_t a) { io[(long)d].active = a; }
static void o_tag(void *d, struct zdwl_ipc_output_v2 *o, uint32_t t, uint32_t s, uint32_t c, uint32_t f) {}
static void o_layout(void *d, struct zdwl_ipc_output_v2 *o, uint32_t l) { io[(long)d].layout = l; }
static void o_title(void *d, struct zdwl_ipc_output_v2 *o, const char *t) {}
static void o_appid(void *d, struct zdwl_ipc_output_v2 *o, const char *a) {}
static void o_lsym(void *d, struct zdwl_ipc_output_v2 *o, const char *s) {}
static void o_frame(void *d, struct zdwl_ipc_output_v2 *o) {}
static void o_fs(void *d, struct zdwl_ipc_output_v2 *o, uint32_t f) {}
static void o_fl(void *d, struct zdwl_ipc_output_v2 *o, uint32_t f) {}
static void o_geom(void *d, struct zdwl_ipc_output_v2 *o, int32_t x, int32_t y, int32_t w, int32_t h) {}
static const struct zdwl_ipc_output_v2_listener olis = {
	.toggle_visibility = o_toggle, .active = o_active, .tag = o_tag, .layout = o_layout,
	.title = o_title, .appid = o_appid, .layout_symbol = o_lsym, .frame = o_frame,
	.fullscreen = o_fs, .floating = o_fl, .focused_geometry = o_geom };

static void g_add(void *d, struct wl_registry *r, uint32_t name, const char *iface, uint32_t ver) {
	if (!strcmp(iface, zdwl_ipc_manager_v2_interface.name))
		mgr = wl_registry_bind(r, name, &zdwl_ipc_manager_v2_interface, ver < 2 ? ver : 2);
	else if (!strcmp(iface, wl_output_interface.name) && nouts < MAXO)
		outs[nouts++] = wl_registry_bind(r, name, &wl_output_interface, 1);
}
static void g_rm(void *d, struct wl_registry *r, uint32_t n) {}
static const struct wl_registry_listener rlis = { g_add, g_rm };

int main(int argc, char **argv) {
	int step = (argc > 1 && !strcmp(argv[1], "-p")) ? -1 : 1;
	struct wl_display *dpy = wl_display_connect(NULL);
	if (!dpy) { fprintf(stderr, "no wayland display\n"); return 1; }
	wl_registry_add_listener(wl_display_get_registry(dpy), &rlis, NULL);
	wl_display_roundtrip(dpy);
	if (!mgr) { fprintf(stderr, "dwl-ipc not available\n"); return 1; }
	zdwl_ipc_manager_v2_add_listener(mgr, &mlis, NULL);
	for (long i = 0; i < nouts; i++) {
		io[i].o = zdwl_ipc_manager_v2_get_output(mgr, outs[i]);
		zdwl_ipc_output_v2_add_listener(io[i].o, &olis, (void *)i);
	}
	wl_display_roundtrip(dpy); wl_display_roundtrip(dpy);
	if (nlayouts < 1) return 1;
	for (int i = 0; i < nouts; i++) if (io[i].active || nouts == 1) {
		zdwl_ipc_output_v2_set_layout(io[i].o, (io[i].layout + step + nlayouts) % nlayouts);
		break;
	}
	wl_display_roundtrip(dpy);
	wl_display_disconnect(dpy);
	return 0;
}
