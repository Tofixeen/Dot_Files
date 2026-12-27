#!/bin/sh
# Update systemd and D-Bus with active Wayland environment for screensharing & portals
dbus-update-activation-environment --systemd WAYLAND_DISPLAY DISPLAY XDG_SESSION_TYPE XDG_CURRENT_DESKTOP=wlroots 2>/dev/null
# The GTK one by name and first: a start of it that failed while logging out leaves D-Bus waiting, and GTK apps hang
(systemctl --user reset-failed xdg-desktop-portal-gtk; systemctl --user restart xdg-desktop-portal-gtk
	systemctl --user restart xdg-desktop-portal xdg-desktop-portal-wlr) 2>/dev/null &
# OpenTabletDriver starts when the tablet is plugged in (udev rule); this is for one that is there before the login
systemctl --user is-active -q dev-xppentablet.device && systemctl --user start opentabletdriver.service 2>/dev/null &
# sxhkd removed: it is X11-only and clashed with dwl keybindings (all moved to config.h)
# Start Xsettings daemon to provide crisp fonts and anti-aliasing to GTK / XWayland apps
xsettingsd &
# Dynamic display management (Kanshi)
kanshi &

# Wallpaper: the last picture; on the charger a new one every 5 minutes (swaybg)
/home/tofix/.local/bin/wallpaper-cycle &

# Start status bar
qs -c macbar & # Quickshell bar (was: waybar &)
rfkill block bluetooth &
# Wayland notification daemon (Mako)
# Notifications are shown by the bar (macbar/Notifications.qml); mako is only the D-Bus fallback
# An early notification starts it before the bar is ready, and then it keeps the job: stop it once the bar runs
(sleep 8; pgrep -f '^qs -c macbar' >/dev/null && systemctl --user stop mako.service) &
# Night Shift starts off; turn it on by hand (Super+Shift+H). "auto" instead of "off" follows the sun
/home/tofix/.local/bin/nightshift off &
# Writes the memory in use 90 s after login to ~/.local/state/bootmem.log
/home/tofix/.local/bin/bootmem 90 &
# Clipboard management
wl-paste --watch cliphist store &
# Idle: lock after 10 min, screen off a minute later, always lock before sleep.
# screen-power, not "wlr-randr --off": that one removes the screen, and the lock screen with it
swayidle -w \
	timeout 600 '/home/tofix/.local/bin/lock.sh' \
	timeout 660 '/home/tofix/.local/bin/screen-power off' resume '/home/tofix/.local/bin/screen-power on' \
	before-sleep '/home/tofix/.local/bin/lock.sh' \
	after-resume '/home/tofix/.local/bin/screen-power on; qs -c maclock ipc call lock refresh' \
	lock '/home/tofix/.local/bin/lock.sh' &
