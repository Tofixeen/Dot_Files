#!/bin/sh
# Switch to the next keyboard layout (us <-> ara) by asking dwl to do it.
# dwl then writes ~/.cache/current_kb_layout and refreshes the waybar module itself.
pid=$(pgrep -x dwl | head -1)
[ -z "$pid" ] && exit 1
# An old dwl (started before the update) has no SIGUSR1 handler and would exit on it.
case "$(readlink /proc/$pid/exe)" in
    *"(deleted)"*) notify-send "Keyboard Layout" "Log out and back in once to enable layout switching"; exit 1 ;;
esac
kill -USR1 "$pid"
