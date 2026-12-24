#!/usr/bin/env bash
# Bluetooth state for the bar's Bluetooth menu, as one JSON line: paired and nearby (named) devices.
if ! systemctl -q is-active bluetooth || ! timeout 2 bluetoothctl show 2>/dev/null | grep -q 'Powered: yes'; then
    echo '{"on":false,"devices":[]}'; exit 0
fi
paired=$(timeout 3 bluetoothctl devices Paired 2>/dev/null | awk '{print $2}')
timeout 3 bluetoothctl devices 2>/dev/null | while read -r _ mac name; do
    [ "$name" = "${mac//:/-}" ] && continue          # nearby device without a name
    c=$(timeout 2 bluetoothctl info "$mac" | awk '/Connected:/{print $2}')
    p=false; grep -qx "$mac" <<<"$paired" && p=true
    jq -cn --arg m "$mac" --arg n "$name" --arg c "$c" --argjson p $p '{mac:$m,name:$n,connected:($c=="yes"),paired:$p}'
done | jq -cs '{on:true,devices:.}'
