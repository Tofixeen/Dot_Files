#!/usr/bin/env bash
# Bluetooth on | off. The service is never enabled at boot and the modules stay
# blacklisted, so Bluetooth costs nothing until it is turned on here.
case "$1" in
on)
    rfkill unblock bluetooth
    doas modprobe btusb && doas systemctl start bluetooth || exit 1
    for _ in {1..40}; do   # the adapter needs a moment to load its firmware
        if timeout 2 bluetoothctl show 2>/dev/null | grep -q '^Controller'; then
            for _ in {1..10}; do
                timeout 2 bluetoothctl show | grep -q 'Powered: yes' && exit 0
                timeout 3 bluetoothctl power on >/dev/null 2>&1; sleep 0.2
            done
            exit 1
        fi
        sleep 0.2
    done
    exit 1 ;;
off)
    if systemctl -q is-active bluetooth; then
        timeout 3 bluetoothctl power off >/dev/null 2>&1
        doas systemctl stop bluetooth
    fi
    rfkill block bluetooth
    doas modprobe -r btusb 2>/dev/null
    ! systemctl -q is-active bluetooth ;;
*) echo "usage: ${0##*/} on|off" >&2; exit 2 ;;
esac
