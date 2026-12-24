/* paste-key: press Shift+Insert in the focused window, Wayland or X11.
 * wtype brings its own keymap, and X11 programs then read its keys with the normal one
 * (Insert arrives as Escape). This uses the standard keymap and the real key codes. */
#define _GNU_SOURCE
#include <linux/input-event-codes.h>
#include <stdio.h>
#include <string.h>
#include <sys/mman.h>
#include <time.h>
#include <unistd.h>
#include <wayland-client.h>
#include <xkbcommon/xkbcommon.h>
#include "virtual-keyboard-unstable-v1-client-protocol.h"

static struct wl_seat *seat;
static struct zwp_virtual_keyboard_manager_v1 *mgr;

static void global(void *d, struct wl_registry *r, uint32_t name, const char *i, uint32_t v)
{
	(void)d; (void)v;
	if (!strcmp(i, wl_seat_interface.name) && !seat)
		seat = wl_registry_bind(r, name, &wl_seat_interface, 1);
	else if (!strcmp(i, zwp_virtual_keyboard_manager_v1_interface.name))
		mgr = wl_registry_bind(r, name, &zwp_virtual_keyboard_manager_v1_interface, 1);
}
static void gone(void *d, struct wl_registry *r, uint32_t n) { (void)d; (void)r; (void)n; }
static const struct wl_registry_listener reg = { global, gone };

static uint32_t now(void)
{
	struct timespec t;
	clock_gettime(CLOCK_MONOTONIC, &t);
	return (uint32_t)(t.tv_sec * 1000 + t.tv_nsec / 1000000);
}
static void step(struct wl_display *d) { wl_display_roundtrip(d); usleep(15000); }

int main(void)
{
	struct wl_display *d = wl_display_connect(NULL);
	if (!d) { fputs("paste-key: no Wayland display\n", stderr); return 1; }
	wl_registry_add_listener(wl_display_get_registry(d), &reg, NULL);
	wl_display_roundtrip(d);
	if (!seat || !mgr) { fputs("paste-key: no virtual keyboard support\n", stderr); return 1; }

	struct xkb_context *c = xkb_context_new(XKB_CONTEXT_NO_FLAGS);
	struct xkb_rule_names names = { "evdev", "pc105", "us", "", "" };
	struct xkb_keymap *map = c ? xkb_keymap_new_from_names(c, &names, XKB_KEYMAP_COMPILE_NO_FLAGS) : NULL;
	char *txt = map ? xkb_keymap_get_as_string(map, XKB_KEYMAP_FORMAT_TEXT_V1) : NULL;
	if (!txt) { fputs("paste-key: no keymap\n", stderr); return 1; }
	size_t len = strlen(txt) + 1;
	int fd = memfd_create("keymap", MFD_CLOEXEC);
	if (fd < 0 || write(fd, txt, len) != (ssize_t)len) { perror("paste-key"); return 1; }

	struct zwp_virtual_keyboard_v1 *k = zwp_virtual_keyboard_manager_v1_create_virtual_keyboard(mgr, seat);
	uint32_t shift = 1u << xkb_keymap_mod_get_index(map, XKB_MOD_NAME_SHIFT);
	zwp_virtual_keyboard_v1_keymap(k, WL_KEYBOARD_KEYMAP_FORMAT_XKB_V1, fd, len);
	step(d);
	zwp_virtual_keyboard_v1_key(k, now(), KEY_LEFTSHIFT, 1);
	zwp_virtual_keyboard_v1_modifiers(k, shift, 0, 0, 0);
	step(d);
	zwp_virtual_keyboard_v1_key(k, now(), KEY_INSERT, 1);
	step(d);
	zwp_virtual_keyboard_v1_key(k, now(), KEY_INSERT, 0);
	step(d);
	zwp_virtual_keyboard_v1_key(k, now(), KEY_LEFTSHIFT, 0);
	zwp_virtual_keyboard_v1_modifiers(k, 0, 0, 0, 0);
	step(d);
	zwp_virtual_keyboard_v1_destroy(k);
	return wl_display_roundtrip(d) < 0;
}
