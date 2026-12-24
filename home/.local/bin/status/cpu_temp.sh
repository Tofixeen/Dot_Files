#!/bin/sh
# CPU temperature for waybar; tooltip adds cores, GPU, system and fan.
# Only shell builtins (no cat/awk forks), so a run takes a few milliseconds.
# Sensors are looked up by name because hwmon numbers can change between boots.
rd() { v=; [ -r "$1" ] && read -r v < "$1"; } 2>/dev/null
for h in /sys/class/hwmon/hwmon*; do
    rd "$h/name"
    case $v in coretemp) core=$h ;; thinkpad) tp=$h ;; acpitz) acpi=$h ;; pch_skylake) pch=$h ;; esac
done
[ -z "$core" ] && { echo '{"text": "N/A", "tooltip": "coretemp sensor not found", "class": "normal"}'; exit 0; }
rd "$core/temp1_input"; t=$((v / 1000)); tip="<b>CPU</b>"
for i in "$core"/temp*_input; do
    rd "${i%_input}_label"; l=${v:-temp}; rd "$i"; tip="$tip\\n  $l: $((v / 1000))°C"
done
tip="$tip\\n\\n<b>GPU</b>\\n  Intel UHD 620 (on CPU package): ${t}°C\\n\\n<b>System</b>"
line() { [ -n "$2" ] && { rd "$2/temp1_input"; [ -n "$v" ] && tip="$tip\\n  $1: $((v / 1000))°C"; }; }
line "Motherboard (ACPI)" "$acpi"; line "ThinkPad EC" "$tp"; line "Chipset (PCH)" "$pch"
tip="$tip\\n\\n<b>Fan</b>"; rd "$tp/fan1_input"
if [ -n "$tp" ] && [ -n "$v" ]; then
    rpm=$v; lvl=
    while read -r k x; do [ "$k" = level: ] && lvl=$x; done 2>/dev/null < /proc/acpi/ibm/fan
    [ "$rpm" -eq 0 ] && st=" (stopped, cool enough)" || st=
    tip="$tip\\n  $rpm RPM$st${lvl:+ · level $lvl}"
else tip="$tip\\n  not available"; fi
cls=normal; [ "$t" -ge 70 ] && cls=warning; [ "$t" -ge 85 ] && cls=critical
printf '{"text": "%s°C", "tooltip": "%s", "class": "%s"}\n' "$t" "$tip" "$cls"
