#!/usr/bin/env bash
# Bluetooth label + tooltip. Runs once, then sleeps until BlueZ reports a change.
esc() { sed 's/&/\&amp;/g; s/</\&lt;/g; s/>/\&gt;/g'; }
bt() { timeout 2 bluetoothctl "$@" 2>/dev/null; }
show() {
    text=Off cls=off tip="Bluetooth: Off"
    if systemctl -q is-active bluetooth && bt show | grep -q 'Powered: yes'; then
        text=On cls=on tip="Bluetooth: On, nothing connected"; n=0
        while read -r _ m name; do
            ((n++)) || { tip="Bluetooth: Connected"; first=$name; }
            b=$(bt info "$m" | sed -n 's/.*Battery Percentage:.*(\([0-9]*\)).*/\1/p')
            tip+=$'\n'"$(esc <<<"$name")${b:+ ($b%)}"
        done < <(bt devices Connected | grep '^Device')
        if ((n)); then
            cls=connected text=$first; ((${#text} > 16)) && text="${text:0:15}…"
            text=$(esc <<<"$text"); ((n > 1)) && text+=" +$((n-1))"
        fi
    fi
    jq -cn --arg t "$text" --arg c "$cls" --arg tip "$tip" '{text:$t,class:$c,tooltip:$tip}'
}
exec 3< <(exec setpriv --pdeathsig TERM gdbus monitor --system --dest org.bluez 2>/dev/null); P=$!
trap 'kill $P 2>/dev/null' EXIT; trap exit TERM INT HUP
show
while read -r -u 3 line; do
    case $line in   # signal strength reports during a scan are ignored
        *"'Connected'"*|*"'Powered'"*|*"'Percentage'"*|*"The name org.bluez"*|*InterfacesRemoved*Adapter1*) ;;
        *) continue ;;
    esac
    while read -r -t 0.2 -u 3 line; do :; done   # merge a burst into one update
    show
done
