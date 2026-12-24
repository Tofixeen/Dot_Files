#!/usr/bin/env bash
# Volume label + tooltip: output device, volume, mute, mic, apps playing.
# Runs once and then sleeps until the sound server reports a change.
esc() { sed 's/&/\&amp;/g; s/</\&lt;/g; s/>/\&gt;/g'; }
show() {
read -r _ v m <<<"$(wpctl get-volume @DEFAULT_AUDIO_SINK@ 2>/dev/null)"
read -r _ mv mm <<<"$(wpctl get-volume @DEFAULT_AUDIO_SOURCE@ 2>/dev/null)"
pct=$(awk -v x="$v" 'BEGIN{printf "%d", x*100}'); mpct=$(awk -v x="$mv" 'BEGIN{printf "%d", x*100}')
sink=$(wpctl inspect @DEFAULT_AUDIO_SINK@ 2>/dev/null | sed -n 's/.*node.description = "\(.*\)"/\1/p' | head -1)
src=$(wpctl inspect @DEFAULT_AUDIO_SOURCE@ 2>/dev/null | sed -n 's/.*node.description = "\(.*\)"/\1/p' | head -1)
apps=$(LC_ALL=C pactl list sink-inputs 2>/dev/null | awk -F' = ' '/^Sink Input #/{if(n!=""&&!c)a[n]=1;n="";c=0} /Corked: yes/{c=1} /application.name = /{gsub(/"/,"",$2);n=$2} END{if(n!=""&&!c)a[n]=1; for(k in a) printf "%s%s",(o++?", ":""),k}')
if [[ -n $m ]]; then text="Mute"; cls=muted; st='<span color="#ff453a">muted</span>'; else text="${pct}%"; cls=on; st="<b>${pct}%</b>"; fi
[[ -n $mm ]] && mst='<span color="#ff453a">muted</span>' || mst="<b>${mpct}%</b>"
tip="<b>󰕾 Sound</b>
Output: $(esc <<<"${sink:-?}")
Volume: $st
Mic: $(esc <<<"${src:-?}") — $mst
Playing: $(esc <<<"${apps:-nothing}")

<span color='#8e8e93'>Left: mute · Right: pavucontrol · Scroll: ±5%</span>"
jq -cn --arg t "$text" --arg c "$cls" --arg tip "$tip" '{text:$t,class:$c,tooltip:$tip}'
}
exec 3< <(exec setpriv --pdeathsig TERM pactl subscribe 2>/dev/null); P=$!
trap 'kill $P 2>/dev/null' EXIT; trap exit TERM INT HUP
show
while read -r -u 3 line; do
  [[ $line == *"on sink"* || $line == *"on source"* || $line == *"on server"* ]] || continue
  # A change of the volume itself shows at once. Apps starting and stopping
  # streams (browsers do it constantly) only touch the tooltip: at most every 5 s.
  if [[ $line == *"on sink-input"* || $line == *"on source-output"* ]]; then
    end=$((SECONDS + 5))
    while (( SECONDS < end )) && { read -r -t 1 -u 3 line || (( $? > 128 )); }; do
      [[ $line == *"on sink #"* || $line == *"on source #"* || $line == *"on server"* ]] && break
      line=
    done
  fi
  while read -r -t 0.05 -u 3 line; do :; done   # merge a burst into one update
  show
done
