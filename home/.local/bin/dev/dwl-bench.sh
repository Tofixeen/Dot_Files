#!/bin/sh
# Cost of dwl animations: CPU ms and GPU ms per animation, headless 1920x1080.
# usage: bench.sh /path/to/dwl [label]
BIN=$1; L=${2:-$1}
S=${TMPDIR:-/tmp}/dwlbench.$$; mkdir -p $S; export XDG_RUNTIME_DIR=$S
WLR_BACKENDS=headless WLR_RENDERER=gles2 "$BIN" >$S/log 2>&1 & P=$!
sleep 3; export WAYLAND_DISPLAY=wayland-0
wlr-randr --output HEADLESS-1 --custom-mode 1920x1080 >/dev/null 2>&1
k(){ wtype "$@"; }
k -M alt -M shift -k Return -m shift -m alt; sleep 1; k -M alt -M shift -k Return -m shift -m alt; sleep 1
k -M alt -M shift -k Return -m shift -m alt; sleep 4
cpu(){ awk '{print ($14+$15)*10}' /proc/$P/stat; }
gpu(){ for f in /proc/$P/fdinfo/*; do awk '/drm-client-id/{id=$2}/drm-engine-render/{print id, $2}' $f 2>/dev/null; done | sort -u | awk '{s+=$2} END{printf "%d", s/1e6}'; }
m(){ c0=$(cpu); g0=$(gpu); eval "$2"; c1=$(cpu); g1=$(gpu)
     printf "%-10s %-22s cpu %5.1f ms  gpu %5.1f ms per anim\n" "$L" "$1" $(echo "($c1-$c0)/$3" | bc -l) $(echo "($g1-$g0)/$3" | bc -l); }
m idle-2s 'sleep 2' 1
m minimise+restore 'for i in 1 2 3 4 5 6 7 8 9 10; do k -M alt n -m alt; sleep 1; k -M alt -M shift n -m shift -m alt; sleep 1; done' 20
m fullscreen 'for i in 1 2 3 4 5 6 7 8 9 10; do k -M alt e -m alt; sleep 1; done' 10
m tile-swap 'for i in 1 2 3 4 5 6 7 8 9 10; do k -M alt -k Return -m alt; sleep 1; done' 10
m tag-switch 'for i in 1 2 3 4 5; do k -M alt 2 -m alt; sleep 1; k -M alt 1 -m alt; sleep 1; done' 10
for p in $(pgrep -u $(id -u)); do grep -qz "XDG_RUNTIME_DIR=$S" /proc/$p/environ 2>/dev/null && kill $p; done
rm -rf $S
