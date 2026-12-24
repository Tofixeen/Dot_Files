#!/bin/sh
# Menu under the power icon: power management on top, session actions below.
menu() { "$HOME/.local/bin/dmenu" -theme "$HOME/.config/rofi/menu.rasi" -i -l "$1" -p "$2"; }
# run in a terminal, keep it open afterwards
term() { t=$1; shift; setsid -f st -T "$t" -e bash -c "$*; echo; read -rsn1 -p 'press any key to close'" >/dev/null 2>&1; }
edit() { setsid -f st -T "edit $1" -e sudoedit "$1" >/dev/null 2>&1; }

case $(menu 13 "Power Management" <<E
󰂄   Power Status (TLP)
󰓅   RAPL Cap Status
󰔏   Throttled Status
󰈙   Edit TLP Config
󰈙   Edit Throttled Config
󰈙   View rapl-cap Script
────────────────────
󰌾   Lock Screen
󰤄   Sleep
󰒲   Hibernate
󰍃   Log Out
󰜉   Restart
󰐥   Shut Down
E
) in
*TLP\)*)       term "TLP status" "sudo tlp-stat -s -b -p | less -R" ;;
*RAPL*)        term "rapl-cap" "systemctl status rapl-cap.service --no-pager; echo; journalctl -u rapl-cap -n 30 --no-pager" ;;
*"Throttled S"*) term "throttled" "systemctl status throttled.service --no-pager; echo; journalctl -u throttled -n 30 --no-pager" ;;
*"Edit TLP"*)  edit /etc/tlp.d/01-power.conf ;;
*"Edit Thr"*)  edit /etc/throttled.conf ;;
*rapl-cap*)    term "rapl-cap script" "less /usr/local/bin/rapl-cap" ;;
*Lock*)      exec "$HOME/.local/bin/lock.sh" ;;
*Sleep*)     systemctl suspend ;;
*Hibernate*) systemctl hibernate || notify-send "Hibernate failed" "See: journalctl -b -u systemd-hibernate" ;;
*"Log Out"*) pkill -x dwl ;;
*Restart*)   systemctl reboot ;;
*Shut*)      systemctl poweroff ;;
esac
