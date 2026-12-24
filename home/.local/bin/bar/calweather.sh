#!/usr/bin/env bash
# Calendar + weather in a small st window under the clock.
#   calweather.sh toggle   open it, or close it when it is already open
#   calweather.sh fetch    refresh the weather cache only (older than 30 min, or "fetch force")
# Weather: wttr.in, fetched only when opened and kept for 30 minutes. The place
# is guessed from your IP; to fix it: echo "Cairo" > ~/.config/weather_location
if [[ $1 == toggle ]]; then
  pkill -f '^st -n barpop ' && exit
  exec setsid -f st -n barpop -T "Calendar" -g 60x21 -e "$0" >/dev/null 2>&1
fi
C=${XDG_CACHE_HOME:-$HOME/.cache}/weather.json; LOC=$(cat "$HOME/.config/weather_location" 2>/dev/null)
B=$'\e[1m' D=$'\e[90m' A=$'\e[34m' R=$'\e[0m'; m=0; state=
icon() { case $1 in 113) i=󰖙 c=33;; 116) i=󰖕 c=33;; 119|122) i=󰖐 c=37;; 143|248|260) i=󰖑 c=37;;
  200|386|389|392|395) i=󰖓 c=35;; 179|182|185|227|230|281|284|31[1478]|32[03369]|33[258]|35[0]|36[258]|37[147]) i=󰖘 c=36;; *) i=󰖗 c=34;; esac; printf '\e[%sm%s\e[0m' $c $i; }
fresh() { [[ -s $C && $(( $(date +%s) - $(stat -c %Y "$C") )) -lt 1800 && ( -z $LOC || $C -nt $HOME/.config/weather_location ) ]]; }
fetch() { curl -sf -m 10 -A curl "https://wttr.in/$(jq -rn --arg l "$LOC" '$l|@uri')?format=j1" -o "$C.new" \
  && jq -e '(.data//.).weather' "$C.new" >/dev/null 2>&1 && mv "$C.new" "$C" || { rm -f "$C.new"; false; }; }
# calweather.sh fetch [force]: only refresh the cache (for the bar's weather widget)
if [[ $1 == fetch ]]; then { [[ $2 != force ]] && fresh; } || fetch; exit; fi
draw() {
  printf '\e[2J\e[H\n'
  cal --color=always "$(date -d "$(date +%Y-%m-15) $m month" +%Y-%m-01 | { IFS=- read -r y mo d; [[ $m == 0 ]] && date +%Y-%m-%d || echo "$y-$mo-$d"; })" | sed 's/^/                   /'
  printf '  %s\n' "${D}────────────────────────────────────────────────────────${R}"
  if [[ -s $C ]]; then
    IFS=$'\t' read -r place t f h w code desc rise set < <(jq -r '(.data//.)|[.nearest_area[0].areaName[0].value,(.current_condition[0]|.temp_C,.FeelsLikeC,.humidity,.windspeedKmph,.weatherCode,(.weatherDesc[0].value|gsub("^ +| +$";""))),(.weather[0].astronomy[0]|.sunrise,.sunset)]|@tsv' "$C")
    [[ -n $LOC ]] && place=$LOC
    printf '   %s  %s%s°C%s  %s   %s%s%s\n' "$(icon "$code")" "$B" "$t" "$R" "$desc" "$D" "$place" "$R"
    printf '   %sFeels %s°  ·  Humidity %s%%  ·  Wind %s km/h%s\n   %sSunrise %s  ·  Sunset %s%s\n\n' "$D" "$f" "$h" "$w" "$R" "$D" "$rise" "$set" "$R"
    while IFS=$'\t' read -r d lo hi code rain; do
      printf '   %-10s %s   %s%3s°%s %s/ %s°%s   %srain %s%%%s\n' "$(date -d "$d" '+%a %d %b')" "$(icon "$code")" "$B" "$hi" "$R" "$D" "$lo" "$R" "$A" "$rain" "$R"
    done < <(jq -r '(.data//.).weather[]|[.date,.mintempC,.maxtempC,.hourly[4].weatherCode,([.hourly[].chanceofrain|tonumber]|max)]|@tsv' "$C")
  fi
  printf '\n   %s%s%s' "$D" "${state:-←/→ month   t today   r refresh   q close}" "$R"
}
stty -echo; printf '\e[?25l'
if fresh; then draw; else state="Loading weather…"; draw; fetch && state= || state="Weather unavailable (offline?)   r retry   q close"; draw; fi
while IFS= read -rsn1 k; do
  [[ $k == $'\e' ]] && { read -rsn2 -t 0.02 k || exit; }
  case $k in q) exit;; h|'[D'|OD) ((m--));; l|'[C'|OC) ((m++));; t) m=0;; r) state="Loading weather…"; draw; fetch && state= || state="Weather unavailable (offline?)   r retry   q close";; *) continue;; esac
  draw
done
