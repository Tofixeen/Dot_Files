#!/bin/sh
# Run inkpane on a private D-Bus so its tray icon never appears in waybar.
# Usage: inkpane-ctl.sh [toggle|on|off|quit|kill]
RUN="${XDG_RUNTIME_DIR:-/tmp}/inkpane-bus"
start_bus() {
    addr=$(dbus-daemon --session --fork --print-address=1 --print-pid=0 2>/dev/null | head -1)
    echo "$addr" > "$RUN"
}
[ -s "$RUN" ] && DBUS_SESSION_BUS_ADDRESS=$(cat "$RUN") dbus-send --session --dest=org.freedesktop.DBus / org.freedesktop.DBus.Peer.Ping 2>/dev/null || start_bus
export DBUS_SESSION_BUS_ADDRESS=$(cat "$RUN")
ensure() { pgrep -x inkpane >/dev/null || { setsid inkpane >/dev/null 2>&1 & sleep 0.5; }; }
case "${1:-toggle}" in
    toggle) if pgrep -x inkpane >/dev/null; then inkpane --toggle; else ensure; inkpane --on; fi ;;
    on)     ensure; inkpane --on ;;
    off)    pgrep -x inkpane >/dev/null && inkpane --off ;;
    quit)   pgrep -x inkpane >/dev/null && inkpane --quit ;;
    kill)   pkill -KILL -x inkpane ;;
esac
exit 0
