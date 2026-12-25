#!/bin/sh
# Power state for the menus: mode (ac|battery|saver), manual saver flag, turbo, threads, CPU ceiling in GHz,
# and whether hibernation can work (it needs swap on a disk or a swapfile, zram is lost at power-off).
P=/sys/devices/system/cpu/intel_pstate
read -r nt < $P/no_turbo; read -r pct < $P/max_perf_pct; read -r base < /sys/devices/system/cpu/cpu0/cpufreq/base_frequency
b() { "$@" >/dev/null 2>&1 && echo true || echo false; }
ghz=$(awk -v nt="$nt" -v p="$pct" -v b="$base" 'BEGIN {
    max = 3600000                                   # i5-8350U turbo
    f = max * p / 100; if (nt == 1 && f > b) f = b; printf "%.1f", f / 1e6 }')
printf '{"mode":"%s","saver":%s,"turbo":%s,"threads":%s,"ghz":%s,"hibernate":%s}\n' "$(cat /run/power-mode 2>/dev/null)" \
  "$(b test -e /run/power-saver)" "$(b test "$nt" = 0)" "$(nproc)" "$ghz" "$(b grep -qE '^/(dev/[^z]|[^d])' /proc/swaps)"
