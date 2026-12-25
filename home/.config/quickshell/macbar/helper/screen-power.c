/* screen-power on|off: switch all screens on or off (wlr-output-power-management).
 * Unlike "wlr-randr --off" the screen stays part of the desktop: windows, bar and
 * lock screen keep their place, and typing goes on into the lock screen. */
#include <stdio.h>
#include <string.h>
#include <wayland-client.h>
#include "wlr-output-power-management-unstable-v1-client-protocol.h"

static struct zwlr_output_power_manager_v1 *mgr;
static struct wl_output *outs[16];
static int n;

static void global(void *d, struct wl_registry *r, uint32_t name, const char *i, uint32_t v)
{
	(void)d; (void)v;
	if (!strcmp(i, wl_output_interface.name) && n < 16)
		outs[n++] = wl_registry_bind(r, name, &wl_output_interface, 1);
	else if (!strcmp(i, zwlr_output_power_manager_v1_interface.name))
		mgr = wl_registry_bind(r, name, &zwlr_output_power_manager_v1_interface, 1);
}
static void gone(void *d, struct wl_registry *r, uint32_t name) { (void)d; (void)r; (void)name; }
static const struct wl_registry_listener reg = { global, gone };

int main(int argc, char **argv)
{
	int on = argc == 2 && !strcmp(argv[1], "on");
	struct wl_display *dpy;

	if (argc != 2 || (!on && strcmp(argv[1], "off")))
		return fprintf(stderr, "usage: screen-power on|off\n"), 2;
	if (!(dpy = wl_display_connect(NULL)))
		return fprintf(stderr, "screen-power: no Wayland display\n"), 1;
	wl_registry_add_listener(wl_display_get_registry(dpy), &reg, NULL);
	wl_display_roundtrip(dpy);
	if (!mgr)
		return fprintf(stderr, "screen-power: not supported by the compositor\n"), 1;
	for (int i = 0; i < n; i++)
		zwlr_output_power_v1_set_mode(zwlr_output_power_manager_v1_get_output_power(mgr, outs[i]), on);
	return wl_display_roundtrip(dpy) < 0;
}
