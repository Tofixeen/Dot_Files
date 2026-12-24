#!/usr/bin/env bash
# bt-connect.sh connect|disconnect|forget|scan MAC NAME  (pairs + trusts first when needed)
bt() { timeout "${T:-8}" bluetoothctl "$@"; }
say() { notify-send -a Bluetooth "$@"; }
m=$2; n=${3:-$2}
case $1 in
scan) T=10 bt --timeout 6 scan on >/dev/null ;;
disconnect) T=10 bt disconnect "$m" >/dev/null && say "Bluetooth" "Disconnected from $n" ;;
forget) bt remove "$m" >/dev/null && say "Bluetooth" "Forgot $n" ;;
connect)
    if ! bt info "$m" | grep -q 'Paired: yes'; then
        T=30 bt --agent NoInputNoOutput pair "$m" >/dev/null
        bt info "$m" | grep -q 'Paired: yes' || { say -u critical "Bluetooth" "Could not pair with $n. Is it in pairing mode?"; exit 1; }
        bt trust "$m" >/dev/null
    fi
    T=20 bt connect "$m" >/dev/null
    if bt info "$m" | grep -q 'Connected: yes'; then say "Bluetooth" "Connected to $n"
    else say -u critical "Bluetooth" "Failed to connect to $n."; fi ;;
esac
