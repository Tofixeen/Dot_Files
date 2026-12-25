#!/bin/sh
# Lock the screen once; returns when it is locked, so suspend can go on safely.
# The lock screen is quickshell/maclock. If it cannot start or ends without the right
# password, swaylock takes over: the session is never left open or stuck.
run=${XDG_RUNTIME_DIR:-/run/user/$(id -u)}
log=$run/lock.log
wait_locked() {               # at most 4 s
	i=0
	while [ $i -lt 80 ]; do
		grep -q ' LOCKED\|: LOCKED' "$log" && return 0
		pgrep -x swaylock >/dev/null && sleep 0.5 && return 0
		sleep 0.05; i=$((i + 1))
	done
	return 1
}
exec 9>"$run/lock.lock"
flock -n 9 || { wait_locked; exit 0; }   # locked already, or just about to be
: >"$log"
[ -r ~/.cache/theme/sh ] && . ~/.cache/theme/sh

export bg log
setsid sh -c '
	qs --no-color -c maclock >>"$log" 2>&1 &
	echo $! >"$log.pid"; wait $!
	grep -q UNLOCKED "$log" || exec swaylock -c "${bg:-1c1c1e}" --show-failed-attempts
' </dev/null >/dev/null 2>&1 &

wait_locked && exit 0
kill "$(cat "$log.pid")"     # hangs: swaylock is next
sleep 0.7
