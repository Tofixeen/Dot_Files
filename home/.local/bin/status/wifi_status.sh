#!/usr/bin/env bash

# Fast, low-power Wi-Fi check via iw with timeout safeguard
link_info=$(timeout 0.8 iw dev wlan0 link 2>/dev/null)
ssid=$(printf '%s\n' "$link_info" | sed -n 's/^[[:space:]]*SSID: //p')

# Fallback to iwctl with timeout if iw didn't get SSID
if [ -z "$ssid" ]; then
    ssid=$(timeout 0.8 iwctl station wlan0 show 2>/dev/null | awk 'index($0, "Connected network") {print substr($0, 35)}' | xargs)
fi

# radio off = interface administratively down (IFF_UP clear); "down" also means "not connected"
operstate=up; (( $(cat /sys/class/net/wlan0/flags 2>/dev/null || echo 0) & 1 )) || operstate=down
esc=${ssid//\\/\\\\}; esc=${esc//\"/\\\"}

if [ -n "$ssid" ]; then
    signal=$(printf '%s\n' "$link_info" | awk '/signal:/ {print $2 " " $3}')
    ip_addr=$(ip -4 addr show wlan0 2>/dev/null | awk '/inet / {print $2}' | cut -d/ -f1)
    
    tooltip="Wi-Fi: Connected\\nSSID: $esc"
    [ -n "$ip_addr" ] && tooltip="$tooltip\\nIP: $ip_addr"
    [ -n "$signal" ] && tooltip="$tooltip\\nSignal: $signal"
    
    printf '{"text": "%s", "tooltip": "%s", "class": "connected"}\n' "$esc" "$tooltip"
elif [ "$operstate" = "down" ]; then
    printf '{"text": "Off", "tooltip": "Wi-Fi: Disabled / Down", "class": "disabled"}\n'
else
    # Check Ethernet
    eth_state=$(cat /sys/class/net/enp*/operstate 2>/dev/null || cat /sys/class/net/eth*/operstate 2>/dev/null)
    if [ "$eth_state" = "up" ]; then
        eth_ip=$(ip -4 addr show enp0s31f6 2>/dev/null | awk '/inet / {print $2}' | cut -d/ -f1)
        printf '{"text": "Ethernet", "tooltip": "Ethernet: Connected\\nIP: %s", "class": "ethernet"}\n' "$eth_ip"
    else
        printf '{"text": "Offline", "tooltip": "Wi-Fi: Disconnected", "class": "disconnected"}\n'
    fi
fi
