#!/usr/bin/env bash
# Recording dot (own waybar module) with a status tooltip: screen share, recorders, mic, camera.
esc() { sed 's/&/\&amp;/g; s/</\&lt;/g; s/>/\&gt;/g'; }
# The full check is expensive, so it only runs when something changed: a PipeWire
# node appeared or vanished, a recorder process started, or the camera was opened.
line() { # icon label value
  if [[ -n $3 ]]; then printf '<span color="#ff453a">●</span> %s  <b>%s</b>: %s' "$1" "$2" "$(esc <<<"$3")"
  else printf '<span color="#48484a">○</span> %s  <b>%s</b>: <span color="#8e8e93">off</span>' "$1" "$2"; fi
}
show() {
rec=0
# Screen: portal screencast streams (OBS, Discord, browsers...) -> list consumers of xdpw nodes
dump=$(pw-dump 2>/dev/null)
xdpw_ids=$(jq -r '.[]|select(.type=="PipeWire:Interface:Node")|select(.info.props|(."application.process.binary"=="xdg-desktop-portal-wlr") or (."node.name"//""|test("^(xdpw|xdg-desktop-portal-)")) or (."media.name"//""|startswith("xdpw-stream")))|.id' <<<"$dump")
screen_apps=""
if [[ -n $xdpw_ids ]]; then
  rec=1
  screen_apps=$(jq -r --argjson ids "[$(paste -sd, <<<"$xdpw_ids")]" '
    [.[]|select(.type=="PipeWire:Interface:Node")] as $n |
    [.[]|select(.type=="PipeWire:Interface:Link")|select(.info["output-node-id"] as $o | $ids|index($o))|.info["input-node-id"]] as $in |
    $n[]|select(.id as $i|$in|index($i))|.info.props|(."application.name"//."node.name")' <<<"$dump" | sort -u | paste -sd, | sed 's/,/, /g')
  [[ -z $screen_apps ]] && screen_apps="screencast"
fi
# Portal nodes are often hidden from other clients (permissions), so also look at the
# consumer side: video input streams with role Screen, or aimed at a node we cannot see.
cons=$(jq -r '[.[]|select(.type=="PipeWire:Interface:Node")|.id] as $vis |
  .[]|select(.type=="PipeWire:Interface:Node")|.info.props|select(."media.class"=="Stream/Input/Video")|
  select(."media.role"!="Camera")|
  select(."media.role"=="Screen" or ((."node.target"//null) as $t|$t!=null and (($vis|index($t))==null)))|
  (."application.name"//."media.name"//."node.name")' <<<"$dump" | sort -u | paste -sd, | sed 's/,/, /g')
if [[ -n $cons ]]; then
  rec=1
  [[ -z $screen_apps || $screen_apps == screencast ]] && screen_apps=$cons
fi
recorders=$(pgrep -af '(^|/)(wf-recorder|wl-screenrec|gpu-screen-recorder|kooha|simplescreenrecorder|vokoscreenNG)( |$)' | awk '{sub(".*/","",$2);print $2}' | sort -u | paste -sd, | sed 's/,/, /g')
pgrep -af ffmpeg | grep -qE 'kmsgrab|x11grab|pipewiregrab' && recorders="${recorders:+$recorders, }ffmpeg"
[[ -n $recorders ]] && rec=1
# Mic users (same rules as mic_wave: not corked, not muted)
mic=$(LC_ALL=C pactl list source-outputs 2>/dev/null | awk -F' = ' '
  function f(){ if(n!="" && !c && !m && n!~/[Pp]avucontrol/) a[n]=1; n="";c=0;m=0 }
  /^Source Output #/{f()} /Corked: yes/{c=1} /^[ \t]*Mute: yes/{m=1}
  /application.name = /{gsub(/"/,"",$2);n=$2}
  END{f(); for(k in a) printf "%s%s",(o++?", ":""),k}')
# Camera users
cam=$(for d in /dev/video*; do fuser "$d" 2>/dev/null; done | tr ' ' '\n' | grep -E '^[0-9]+$' | sort -u | xargs -r -I{} cat /proc/{}/comm 2>/dev/null | sort -u)
# Through the portal PipeWire holds the camera: name the programs that get the picture from it
if grep -qE '^(pipewire|wireplumber)$' <<<"$cam"; then
  via=$(jq -r '[.[]|select(.type=="PipeWire:Interface:Node")] as $n |
    [$n[]|select(.info.props|(."media.class"=="Video/Source") and (."node.name"//""|test("^(v4l2|libcamera)")))|.id] as $c |
    [.[]|select(.type=="PipeWire:Interface:Link")|select(.info["output-node-id"] as $o|$c|index($o))|.info["input-node-id"]] as $in |
    $n[]|select(.id as $i|$in|index($i))|.info.props|(."application.name"//."node.name")' <<<"$dump" 2>/dev/null)
  cam=$({ grep -vE '^(pipewire|wireplumber)$' <<<"$cam"; echo "$via"; } | grep . | sort -u)
fi
cam=$(paste -sd, <<<"$cam" | sed 's/,/, /g')

cls=; [[ $rec = 1 ]] && cls=recording
[[ -n $cam ]] && cls="${cls:+$cls }camera"
case $cls in
  recording) head='● RECORDING / SHARING' ;;
  camera) head='● CAMERA IN USE' ;;
  'recording camera') head='● SHARING, CAMERA IN USE' ;;
esac
[[ -n $cls ]] && head="<span color=\"#ff453a\"><b>$head</b></span>" || head='<span color="#30d158"><b>○ Not being recorded</b></span>'
tip="$head
$(line 󰹑 'Screen share' "$screen_apps")
$(line 󰑋 'Recorder' "$recorders")
$(line 󰍬 'Microphone' "$mic")
$(line 󰄀 'Camera' "$cam")"
jq -cn --arg t "$([[ -n $cls ]] && echo '●' || echo '○')" --arg c "${cls:-idle}" --arg tip "$tip" \
  '{text:("<span color=\"#ff453a\">"+$t+"</span>"),class:$c,tooltip:$tip}'
}
exec 3< <(exec setpriv --pdeathsig TERM pw-mon --hide-props --hide-params 2>/dev/null); P=$!
trap 'kill $P 2>/dev/null' EXIT; trap exit TERM INT HUP
declare -A node; ev=; id=; dirty=1; old=
state() { # cheap signature: recorder processes (comm is cut to 15 chars) + camera users
  cam=0; [[ -r /sys/module/uvcvideo/refcnt ]] && read -r cam < /sys/module/uvcvideo/refcnt
  sig="$cam $("$HOME/.local/bin/status/rec_procs")"
}
while :; do
  kill -0 $PPID 2>/dev/null || exit 0      # the bar is gone: do not stay behind
  if read -r -t 4 -u 3 k v _; then
    case $k in
      added:|removed:|changed:) ev=$k ;;
      id:) id=$v; [[ $ev == removed: && -n ${node[$id]} ]] && { unset "node[$id]"; dirty=1; } ;;
      # links too: they tell which program receives the picture
      type:) [[ $ev == added: && $v == PipeWire:Interface:@(Node|Link) ]] && { node[$id]=1; dirty=1; } ;;
    esac
    read -r -t 0 -u 3 && continue            # drain what is already queued
    [[ $dirty = 1 ]] || continue
    sleep 0.4                                # let the links settle
  elif (( $? <= 128 )); then exit 1; fi      # pw-mon ended
  state
  [[ $dirty = 1 || $sig != "$old" ]] && show
  dirty=0; old=$sig
done
