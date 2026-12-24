#!/usr/bin/env bash
# Waybar mic activity: flat line when idle, animated wave while something captures the mic.
# Event-driven: no polling while idle (waits on `pactl subscribe`); frames precomputed, no forks per frame.
# The picture is a CSS class per frame (w0..w11), drawn by waybar/style.css from
# waybar/icons/wave*.svg.in in the colours of the wallpaper.
N=12
idle='{"text":" ","class":"idle","tooltip":"Microphone idle"}'
check() {   # apps capturing audio: not corked, stream not muted, source device not muted; pavucontrol meters excluded
  { LC_ALL=C pactl list sources; echo "#SPLIT#"; LC_ALL=C pactl list source-outputs; } 2>/dev/null | awk -F' = ' '
    function flush(){ if(n!="" && !c && !m && !(src in muted) && n!~/[Pp]avucontrol/) a[n]=1; n=""; c=0; m=0 }
    /^#SPLIT#/ {out=1; next}
    !out && /^Source #/ {cur=substr($0,9)}
    !out && /^[ \t]*Mute: yes/ {muted[cur]=1}
    out && /^Source Output #/ {flush()}
    out && /^[ \t]*Source: / {src=$0; sub(/.*Source: /,"",src)}
    out && /Corked: yes/ {c=1}
    out && /^[ \t]*Mute: yes/ {m=1}
    out && /application.name = / {gsub(/"/,"",$2); n=$2}
    END {flush(); for(k in a) printf "%s%s", (o++?", ":""), k}'
}
exec 3< <(exec setpriv --pdeathsig TERM pactl subscribe 2>/dev/null); P=$!
trap 'kill $P 2>/dev/null' EXIT; trap exit TERM INT HUP
apps=$(check); f=0; shown=""
while :; do
  if [[ -z $apps ]]; then
    [[ $shown != idle ]] && echo "$idle"; shown=idle
    read -r -u 3 line || exit 1                     # block until any PipeWire/Pulse event
    [[ $line == *source* ]] || continue
    apps=$(check)
  else
    shown=active
    printf '{"text":" ","class":["active","w%d"],"tooltip":"Mic in use: %s"}\n' "$f" "$apps"
    f=$(((f+1)%N))
    if read -r -t 0.12 -u 3 line; then               # frame delay doubles as event wait
      [[ $line == *source* ]] && apps=$(check)
    fi
  fi
done
