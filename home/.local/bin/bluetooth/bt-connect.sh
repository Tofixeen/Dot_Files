#!/usr/bin/env bash
# bt-connect.sh connect|disconnect|pair|forget|trust|untrust|rename|scan MAC NAME [NEW NAME]
# connect pairs and trusts first when needed; trusted devices may connect by themselves.
bt() { timeout "${T:-8}" bluetoothctl "$@"; }
say() { notify-send -a Bluetooth "$@"; }
is() { bt info "$m" | grep -q "$1: yes"; }
m=$2; n=${3:-$2}
pair() {
    is Paired && return
    T=30 bt --agent NoInputNoOutput pair "$m" >/dev/null
    is Paired || { say -u critical "Bluetooth" "Could not pair with $n. Is it in pairing mode?"; exit 1; }
    bt trust "$m" >/dev/null
}
case $1 in
scan) T=10 bt --timeout 6 scan on >/dev/null ;;
disconnect) T=10 bt disconnect "$m" >/dev/null && say "Bluetooth" "Disconnected from $n" ;;
forget) bt remove "$m" >/dev/null && say "Bluetooth" "Forgot $n" ;;
trust|untrust) bt "$1" "$m" >/dev/null || say -u critical "Bluetooth" "Could not change $n." ;;
rename)
    p=$(timeout 5 busctl --system tree --list org.bluez | grep -m1 "/dev_${m//:/_}\$")
    [ -n "$p" ] && timeout 5 busctl --system set-property org.bluez "$p" org.bluez.Device1 Alias s "$4" ||
        say -u critical "Bluetooth" "Could not rename $n." ;;
pair) pair; say "Bluetooth" "Paired with $n" ;;
connect)
    pair
    T=20 bt connect "$m" >/dev/null
    if is Connected; then say "Bluetooth" "Connected to $n"
    else say -u critical "Bluetooth" "Failed to connect to $n."; fi ;;
esac
