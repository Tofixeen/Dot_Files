#!/bin/sh
# Update systemd and D-Bus with active Wayland environment for screensharing & portals
dbus-update-activation-environment --systemd WAYLAND_DISPLAY DISPLAY XDG_SESSION_TYPE XDG_CURRENT_DESKTOP=wlroots 2>/dev/null
systemctl --user restart xdg-desktop-portal xdg-desktop-portal-wlr 2>/dev/null &
# OpenTabletDriver starts when the tablet is plugged in (udev rule); this is for one that is there before the login
systemctl --user is-active -q dev-xppentablet.device && systemctl --user start opentabletdriver.service 2>/dev/null &
# sxhkd removed: it is X11-only and clashed with dwl keybindings (all moved to config.h)
# Start Xsettings daemon to provide crisp fonts and anti-aliasing to GTK / XWayland apps
xsettingsd &
# Dynamic display management (Kanshi)
kanshi &

# Fast, minimal Wayland wallpaper (swaybg - zero daemon socket delay)
/home/tofix/.local/bin/set-wallpaper &

# Start status bar
qs -c macbar & # Quickshell bar (was: waybar &)
rfkill block bluetooth &
# Wayland notification daemon (Mako)
# Notifications are shown by the bar (macbar/Notifications.qml); mako is only the D-Bus fallback
# Night Shift starts off; turn it on by hand (Super+Shift+H). "auto" instead of "off" follows the sun
/home/tofix/.local/bin/nightshift off &
# Clipboard management
wl-paste --primary --watch wl-copy cliphist store &
# Idle: lock after 5 min, screen off after 10 min, always lock before sleep
swayidle -w \
	timeout 300 '/home/tofix/.local/bin/lock.sh' \
	timeout 600 'wlr-randr --output eDP-1 --off' resume 'wlr-randr --output eDP-1 --on' \
	before-sleep '/home/tofix/.local/bin/lock.sh' \
	lock '/home/tofix/.local/bin/lock.sh' &
