#!/system/bin/sh
# Robinhood Control - bypass charging and smart charging for Xiaomi / POCO phones
#
# Uses the stock Xiaomi charger "navigation" charge-pause feature:
#   echo 3 > /sys/class/power_supply/battery/smart_chg   -> pause battery charging
#   echo 2 > /sys/class/power_supply/battery/smart_chg   -> resume
# The phone keeps running from the cable; all OEM charger protections stay active.
#
# Modes (any of them can request bypass):
#   bypass=1      manual, always on while charging
#   auto_game=1   on while a listed game is in the foreground
#   auto_limit=1  charge up to <limit>%, then bypass (resume charging below limit-3)
#   heat_guard=1  pause charging at <heat_max>°C battery temperature (resume 3°C lower)
#   night=1       at night charge to <night_limit>%, then to 100% before the next
#                 alarm (or <full_by> when no alarm is set)
# Guard: at or below <min_level>% the battery always charges (until min_level+5).
# Shutdown / reboot: charging is always given back before the phone turns off.
#
# Usage: rh.sh status | on | off | toggle | set <key> <value> | guard | release | apps

PS=${RH_PS:-/sys/class/power_supply}
SMART=$PS/battery/smart_chg
DIR=${RH_DIR:-/data/adb/robinhood}
CONF=$DIR/config
APPLIED=$DIR/applied      # exists while Robinhood owns the pause
PAUSED=$DIR/low_paused    # exists while the low-battery guard lets the battery charge
LIMITED=$DIR/limit_hold   # exists while the charge limit holds bypass on
REASON=$DIR/reason
HOT=$DIR/heat_hold        # exists while the heat guard holds charging paused
NIGHT=$DIR/night_hold     # exists while night charging holds at night_limit
RESUMED=$DIR/resumed       # our last write was "resume" (2)

DEFAULT_GAMES="com.tencent.ig,com.pubg.imobile,com.pubg.krmobile,com.dts.freefireth,com.dts.freefiremax,com.activision.callofduty.shooter,com.garena.game.codm,com.miHoYo.GenshinImpact,com.HoYoverse.hkrpgoversea,com.mobile.legends,com.supercell.brawlstars,com.supercell.clashroyale,com.levelinfinite.sgameGlobal,com.ea.gp.fifamobile,com.roblox.client"

mkdir -p "$DIR"
[ -f "$CONF" ] || printf 'bypass=0\nauto_game=0\nauto_limit=0\nlimit=80\nguard=1\nmin_level=20\ngames=%s\n' "$DEFAULT_GAMES" > "$CONF"
# settings added in v1.9
for kv in heat_guard=1 heat_max=42 night=0 night_start=22 night_limit=80 full_by=07:00; do
	grep -q "^${kv%%=*}=" "$CONF" || echo "$kv" >> "$CONF"
done

conf_get() { sed -n "s/^$1=//p" "$CONF" | tail -n 1; }
conf_set() {
	grep -v "^$1=" "$CONF" > "$CONF.tmp" 2>/dev/null
	echo "$1=$2" >> "$CONF.tmp"
	mv "$CONF.tmp" "$CONF"
}
num() { case "$1" in ''|*[!0-9-]*) echo "";; *) echo "$1";; esac; }
read_int() { num "$(cat "$1" 2>/dev/null)"; }

supported() { [ -e "$SMART" ] && [ -w "$SMART" ]; }
nav_active() {
	v=$(read_int "$SMART")
	[ -n "$v" ] && [ $((v & 2)) -ne 0 ]
}
charger_online() {
	for s in usb ac wireless; do
		[ "$(read_int $PS/$s/online)" = "1" ] && return 0
	done
	return 1
}
foreground_pkg() {
	if [ -n "$RH_FG" ]; then echo "$RH_FG"; return; fi
	dumpsys activity activities 2>/dev/null \
		| grep -m 1 -E 'topResumedActivity|mResumedActivity' \
		| sed -n 's/.* \([a-zA-Z0-9_.]*\)\/.*/\1/p'
}
shutting_down() {
	if [ -n "$RH_SHUTDOWN" ]; then [ "$RH_SHUTDOWN" = 1 ]; return; fi
	[ -n "$(getprop sys.shutdown.requested)" ] || [ -n "$(getprop sys.powerctl)" ]
}
# minutes since midnight
now_min() {
	t=${RH_NOW:-$(date +%H:%M)}
	h=${t%%:*}; m=${t##*:}
	echo $(( ${h#0} * 60 + ${m#0} ))
}
hm_min() {
	case "$1" in [0-2][0-9]:[0-5][0-9]) h=${1%%:*}; m=${1##*:}; echo $(( ${h#0} * 60 + ${m#0} ));; *) echo "";; esac
}
# next alarm clock as minutes since midnight (empty if none in the next 24h)
next_alarm_min() {
	if [ -n "$RH_ALARM" ]; then hm_min "$RH_ALARM"; return; fi
	ms=$(dumpsys alarm 2>/dev/null | grep -A3 -i 'next alarm clock' | grep -o -m1 'time[:=][0-9]\{13\}' | grep -o '[0-9]\{13\}')
	[ -n "$ms" ] || return
	now=$(date +%s)
	s=$((ms / 1000))
	[ "$s" -gt "$now" ] && [ "$s" -le $((now + 86400)) ] || return
	t=$(date -d "@$s" +%H:%M 2>/dev/null) || return
	hm_min "$t"
}
# inside [a, b) on a 24h clock that may wrap at midnight
in_window() {
	n=$1; a=$2; b=$3
	if [ "$a" -le "$b" ]; then [ "$n" -ge "$a" ] && [ "$n" -lt "$b" ]
	else [ "$n" -ge "$a" ] || [ "$n" -lt "$b" ]
	fi
}
in_games() {
	case ",$(conf_get games)," in *",$1,"*) return 0;; esac
	return 1
}

apply_on() {
	supported || return 1
	# the ROM already uses navigation charge limiting: never take it over
	# (a value left by our own resume does not count)
	[ "$(read_int "$SMART")" = "0" ] && rm -f "$RESUMED"
	if nav_active && [ ! -f "$APPLIED" ] && [ ! -f "$RESUMED" ]; then
		return 2
	fi
	echo 3 > "$SMART" 2>/dev/null || return 1
	touch "$APPLIED"
}
apply_off() {
	supported || return 1
	[ -f "$APPLIED" ] || return 0
	echo 2 > "$SMART" 2>/dev/null || return 1
	rm -f "$APPLIED"
	touch "$RESUMED"
}

update_description() {
	PROP=${MODDIR:-/data/adb/modules/robinhood_control}/module.prop
	[ -f "$PROP" ] || return
	r=$(cat "$REASON" 2>/dev/null)
	if ! supported; then d="❌ Not supported on this ROM (smart_chg missing)"
	elif [ -f "$PAUSED" ]; then d="⚠️ Battery low: charging normally"
	elif [ -f "$APPLIED" ] && [ "$r" = hot ]; then d="🌡️ Hot: charging paused, power from cable"
	elif [ -f "$APPLIED" ]; then d="⚡ Bypass ON ($r): power from cable"
	else
		m=""
		[ "$(conf_get bypass)" = "1" ] && m="$m manual"
		[ "$(conf_get auto_game)" = "1" ] && m="$m games"
		[ "$(conf_get auto_limit)" = "1" ] && m="$m limit-$(conf_get limit)%"
		[ "$(conf_get night)" = "1" ] && m="$m night"
		[ -n "$m" ] && d="🔋 Charging normally · auto:$m" || d="🔋 Bypass OFF"
	fi
	sed -i "s|^description=.*|description=$d|" "$PROP"
}

release() {
	apply_off
	rm -f "$REASON" "$LIMITED" "$HOT" "$NIGHT" "$PAUSED"
	echo "shutdown" > "$DIR/last_release"
}

guard_once() {
	# reboot / power off: give charging back first, so the phone never stops
	# with charging paused
	if shutting_down; then release; return; fi
	min=$(num "$(conf_get min_level)"); [ -n "$min" ] || min=20
	lim=$(num "$(conf_get limit)"); [ -n "$lim" ] || lim=80
	cap=$(read_int $PS/battery/capacity)
	online=0; charger_online && online=1

	# 1. what is asked for
	want=0; why=""
	if [ "$(conf_get bypass)" = "1" ]; then want=1; why="manual"; fi
	if [ $want = 0 ] && [ "$(conf_get auto_game)" = "1" ] && [ $online = 1 ]; then
		fg=$(foreground_pkg)
		if [ -n "$fg" ] && in_games "$fg"; then want=1; why="game: $fg"; fi
	fi
	if [ "$(conf_get auto_limit)" = "1" ] && [ -n "$cap" ]; then
		if [ "$cap" -ge "$lim" ] || { [ -f "$LIMITED" ] && [ "$cap" -gt $((lim - 3)) ]; }; then
			touch "$LIMITED"
			[ $want = 0 ] && { want=1; why="limit ${lim}%"; }
		else
			rm -f "$LIMITED"
		fi
	else
		rm -f "$LIMITED"
	fi
	# night charging: hold at night_limit until 90 min before the alarm / full_by
	if [ "$(conf_get night)" = "1" ] && [ $online = 1 ] && [ -n "$cap" ]; then
		nl=$(num "$(conf_get night_limit)"); [ -n "$nl" ] || nl=80
		st=$(num "$(conf_get night_start)"); [ -n "$st" ] || st=22
		full=$(next_alarm_min); [ -n "$full" ] || full=$(hm_min "$(conf_get full_by)"); [ -n "$full" ] || full=420
		end=$(( (full - 90 + 1440) % 1440 ))
		if in_window "$(now_min)" $((st * 60)) "$end" && \
		   { [ "$cap" -ge "$nl" ] || { [ -f "$NIGHT" ] && [ "$cap" -gt $((nl - 3)) ]; }; }; then
			touch "$NIGHT"
			[ $want = 0 ] && { want=1; why="night ${nl}%"; }
		else
			rm -f "$NIGHT"
		fi
	else
		rm -f "$NIGHT"
	fi
	# heat guard: a hot battery does not charge, the phone runs from the cable
	temp=$(read_int $PS/battery/temp)
	hmax=$(num "$(conf_get heat_max)"); [ -n "$hmax" ] || hmax=42
	if [ "$(conf_get heat_guard)" = "1" ] && [ $online = 1 ] && [ -n "$temp" ]; then
		if [ "$temp" -ge $((hmax * 10)) ]; then touch "$HOT"
		elif [ -f "$HOT" ] && [ "$temp" -le $(((hmax - 3) * 10)) ]; then rm -f "$HOT"
		fi
	else
		rm -f "$HOT"
	fi
	[ -f "$HOT" ] && { want=1; why="hot"; }

	# 2. low-battery guard wins
	if [ "$(conf_get guard)" = "1" ] && [ -n "$cap" ]; then
		if [ "$cap" -le "$min" ]; then touch "$PAUSED"
		elif [ -f "$PAUSED" ] && [ "$cap" -ge $((min + 5)) ]; then rm -f "$PAUSED"
		fi
	else
		rm -f "$PAUSED"
	fi
	[ -f "$PAUSED" ] && want=0

	# 3. apply
	if [ $want = 1 ]; then
		echo "$why" > "$REASON"
		[ -f "$APPLIED" ] || apply_on
	else
		rm -f "$REASON"
		apply_off
	fi
	update_description
}

case "$1" in
status)
	echo "supported=$(supported && echo 1 || echo 0)"
	for k in bypass auto_game auto_limit limit guard min_level heat_guard heat_max night night_start night_limit full_by games; do echo "$k=$(conf_get $k)"; done
	echo "heat_hold=$([ -f "$HOT" ] && echo 1 || echo 0)"
	echo "night_hold=$([ -f "$NIGHT" ] && echo 1 || echo 0)"
	echo "next_alarm=$(a=$(next_alarm_min); [ -n "$a" ] && printf '%02d:%02d' $((a / 60)) $((a % 60)))"
	echo "applied=$([ -f "$APPLIED" ] && echo 1 || echo 0)"
	echo "reason=$(cat "$REASON" 2>/dev/null)"
	echo "low_paused=$([ -f "$PAUSED" ] && echo 1 || echo 0)"
	echo "nav_active=$(nav_active && echo 1 || echo 0)"
	echo "smart_chg=$(read_int "$SMART")"
	echo "online=$(charger_online && echo 1 || echo 0)"
	echo "capacity=$(read_int $PS/battery/capacity)"
	echo "temp=$(read_int $PS/battery/temp)"
	echo "current_now=$(read_int $PS/battery/current_now)"
	echo "voltage_now=$(read_int $PS/battery/voltage_now)"
	echo "input_current=$(read_int $PS/usb/input_current_now)"
	echo "input_voltage=$(read_int $PS/usb/voltage_now)"
	echo "status_text=$(cat $PS/battery/status 2>/dev/null)"
	echo "foreground=$(foreground_pkg)"
	echo "kernel=$(uname -r)"
	;;
on)     conf_set bypass 1; guard_once ;;
off)    conf_set bypass 0; guard_once ;;
toggle) if [ "$(conf_get bypass)" = "1" ]; then conf_set bypass 0; else conf_set bypass 1; fi; guard_once ;;
set)
	case "$2" in
	bypass|auto_game|auto_limit|guard|heat_guard|night) [ "$3" = "1" ] || [ "$3" = "0" ] || exit 1 ;;
	heat_max) [ -n "$(num "$3")" ] && [ "$3" -ge 36 ] && [ "$3" -le 48 ] || exit 1 ;;
	night_start) [ -n "$(num "$3")" ] && [ "$3" -ge 18 ] && [ "$3" -le 23 ] || exit 1 ;;
	night_limit) [ -n "$(num "$3")" ] && [ "$3" -ge 50 ] && [ "$3" -le 95 ] || exit 1 ;;
	full_by) [ -n "$(hm_min "$3")" ] || exit 1 ;;
	limit) [ -n "$(num "$3")" ] && [ "$3" -ge 40 ] && [ "$3" -le 100 ] || exit 1 ;;
	min_level) [ -n "$(num "$3")" ] && [ "$3" -ge 5 ] && [ "$3" -le 50 ] || exit 1 ;;
	games) case "$3" in *[!a-zA-Z0-9_.,]*) exit 1;; esac ;;
	*) exit 1 ;;
	esac
	conf_set "$2" "$3"; guard_once ;;
guard)  guard_once ;;
release) release; update_description ;;
apps)   pm list packages -3 2>/dev/null | sed 's/^package://' | sort ;;
*) echo "usage: $0 status|on|off|toggle|set <key> <value>|guard|apps"; exit 1 ;;
esac
