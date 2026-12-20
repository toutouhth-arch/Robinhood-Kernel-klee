#!/system/bin/sh
# Robinhood Performance - CPU/GPU profiles and battery tools for Android phones
#
# Profiles:
#   battery      big CPU clusters capped to <cap>% of their stock maximum,
#                no boost for the app on screen
#   balanced     stock values (nothing changed)
#   performance  every cluster's minimum speed raised to <level>% of its
#                stock maximum, and uclamp.min of the app on screen = <uclamp>%
# Modes:
#   off     stock values
#   smart   profile picked from what the phone is doing:
#           game -> performance, reading app -> battery,
#           anything else -> balanced, screen off -> battery
#   manual  always <profile>
# Heat guard: at <max_temp>°C battery temperature performance falls back
# to balanced (resumes 3°C lower). Stock values come back when a profile ends.
#
# Extra (each can be turned off):
#   gpu=1      Battery caps the GPU to <gpu_cap>%, Performance raises its minimum
#   refresh=1  Smart mode: reading apps at <refresh_low> Hz, games at <refresh_high> Hz
#   doze=1     <doze_delay> min after the screen turns off, go to deep Doze at once
#   stats      battery drain per hour (screen on / off) since unplug, deep sleep %
# Reboot / power off: everything goes back to stock first.
#
# Usage: perf.sh status | mode <off|smart|manual> | profile <battery|balanced|performance>
#                | set <key> <value> | tick | restore | stop | apps

CPU=${RP_CPU:-/sys/devices/system/cpu/cpufreq}
BAT=${RP_BAT:-/sys/class/power_supply/battery}
DIR=${RP_DIR:-/data/adb/robinhood_perf}
CG=${RP_CG:-/dev/cpuctl/top-app}       # foreground app cgroup (uclamp)
CONF=$DIR/config
APPLIED=$DIR/applied   # profile currently applied (battery|performance); absent = stock
HOT=$DIR/hot           # exists while the heat guard holds performance off
SCREEN=$DIR/screen_off # exists while the screen is off (service polls slower)
REASON=$DIR/reason
DOZED=$DIR/dozed       # exists while we hold deep Doze
OFF_SINCE=$DIR/off_since
STATS=$DIR/stats
GPU=${RP_GPU:-$(ls -d /sys/class/devfreq/*mali* /sys/class/devfreq/*gpu* 2>/dev/null | head -n 1)}
CTRL_CONF=/data/adb/robinhood/config   # Robinhood Control game list, if installed

DEFAULT_GAMES="com.tencent.ig,com.pubg.imobile,com.pubg.krmobile,com.dts.freefireth,com.dts.freefiremax,com.activision.callofduty.shooter,com.garena.game.codm,com.miHoYo.GenshinImpact,com.HoYoverse.hkrpgoversea,com.mobile.legends,com.supercell.brawlstars,com.supercell.clashroyale,com.levelinfinite.sgameGlobal,com.ea.gp.fifamobile,com.roblox.client"
DEFAULT_READING="com.amazon.kindle,com.google.android.apps.books,com.flyersoft.moonreader,com.flyersoft.moonreaderp,org.readera,org.readera.premium,com.kobobooks.android,com.adobe.reader,com.xodo.pdf.reader,com.wattpad,com.naver.linewebtoon,app.mihon,eu.kanade.tachiyomi,com.microsoft.office.officehubrow"

mkdir -p "$DIR"
if [ ! -f "$CONF" ]; then
	g=$(sed -n 's/^games=//p' "$CTRL_CONF" 2>/dev/null | tail -n 1)
	[ -n "$g" ] || g=$DEFAULT_GAMES
	printf 'mode=off\nprofile=balanced\nlevel=70\nuclamp=30\ncap=70\nmax_temp=45\ngames=%s\nreading=%s\n' "$g" "$DEFAULT_READING" > "$CONF"
fi

conf_get() { sed -n "s/^$1=//p" "$CONF" | tail -n 1; }
conf_set() {
	grep -v "^$1=" "$CONF" > "$CONF.tmp" 2>/dev/null
	echo "$1=$2" >> "$CONF.tmp"
	mv "$CONF.tmp" "$CONF"
}
# settings added after v1.1, and the old modes (auto/on)
for kv in profile=balanced uclamp=30 cap=70 "reading=$DEFAULT_READING" gpu=1 gpu_cap=70 refresh=1 refresh_low=60 refresh_high=120 doze=1 doze_delay=5; do
	grep -q "^${kv%%=*}=" "$CONF" || echo "$kv" >> "$CONF"
done
case "$(conf_get mode)" in
auto) conf_set mode smart ;;
on)   conf_set mode manual; conf_set profile performance ;;
esac

num() { case "$1" in ''|*[!0-9]*) echo "";; *) echo "$1";; esac; }
read_int() { num "$(cat "$1" 2>/dev/null | tr -d ' \n')"; }
policies() { ls -d "$CPU"/policy* 2>/dev/null; }

foreground_pkg() {
	if [ -n "$RP_FG" ]; then echo "$RP_FG"; return; fi
	dumpsys activity activities 2>/dev/null \
		| grep -m 1 -E 'topResumedActivity|mResumedActivity' \
		| sed -n 's/.* \([a-zA-Z0-9_.]*\)\/.*/\1/p'
}
in_list() {
	case ",$(conf_get "$1")," in *",$2,"*) return 0;; esac
	return 1
}
screen_on() {
	if [ -n "$RP_SCREEN" ]; then [ "$RP_SCREEN" = on ]; return; fi
	dumpsys power 2>/dev/null | grep -q -E 'mWakefulness=Awake|Display Power: state=ON'
}
shutting_down() {
	if [ -n "$RP_SHUTDOWN" ]; then [ "$RP_SHUTDOWN" = 1 ]; return; fi
	[ -n "$(getprop sys.shutdown.requested)" ] || [ -n "$(getprop sys.powerctl)" ]
}
now_s() { echo "${RP_NOW:-$(date +%s)}"; }

# Android settings (a fake store under $RP_SETTINGS for tests)
st_get() {
	if [ -n "$RP_SETTINGS" ]; then cat "$RP_SETTINGS/$1.$2" 2>/dev/null || echo null; return; fi
	settings get "$1" "$2" 2>/dev/null
}
st_put() {
	if [ -n "$RP_SETTINGS" ]; then echo "$3" > "$RP_SETTINGS/$1.$2"; return; fi
	settings put "$1" "$2" "$3" >/dev/null 2>&1
}
st_del() {
	if [ -n "$RP_SETTINGS" ]; then rm -f "$RP_SETTINGS/$1.$2"; return; fi
	settings delete "$1" "$2" >/dev/null 2>&1
}
idle_cmd() {
	if [ -n "$RP_SETTINGS" ]; then echo "$1" >> "$RP_SETTINGS/deviceidle.log"; return; fi
	dumpsys deviceidle "$@" >/dev/null 2>&1
}

# --- refresh rate: AOSP keys, plus Xiaomi keys when the ROM uses them
RR_KEYS="system:peak_refresh_rate system:min_refresh_rate system:user_refresh_rate secure:miui_refresh_rate"
set_refresh() {
	hz=$1
	[ "$(cat "$DIR/rr_now" 2>/dev/null)" = "$hz" ] && return
	for k in $RR_KEYS; do
		ns=${k%%:*}; key=${k#*:}
		cur=$(st_get "$ns" "$key")
		case "$key" in
		peak_refresh_rate|min_refresh_rate) v="$hz.0" ;;
		*) [ "$cur" = null ] && [ ! -f "$DIR/rr_$ns.$key" ] && continue; v=$hz ;;
		esac
		[ -f "$DIR/rr_$ns.$key" ] || echo "$cur" > "$DIR/rr_$ns.$key"
		[ "$key" = min_refresh_rate ] && v=0.0   # keep the panel free to go lower
		st_put "$ns" "$key" "$v"
	done
	echo "$hz" > "$DIR/rr_now"
}
restore_refresh() {
	for f in "$DIR"/rr_system.* "$DIR"/rr_secure.*; do
		[ -f "$f" ] || continue
		k=${f##*/rr_}; ns=${k%%.*}; key=${k#*.}
		v=$(cat "$f")
		if [ "$v" = null ] || [ -z "$v" ]; then st_del "$ns" "$key"; else st_put "$ns" "$key" "$v"; fi
		rm -f "$f"
	done
	rm -f "$DIR/rr_now"
}

# --- deep Doze after the screen has been off for a while
doze_tick() {
	if screen_on; then
		rm -f "$OFF_SINCE"
		[ -f "$DOZED" ] && { idle_cmd unforce; rm -f "$DOZED"; }
		return
	fi
	[ -f "$OFF_SINCE" ] || now_s > "$OFF_SINCE"
	[ "$(conf_get doze)" = "1" ] || return
	[ -f "$DOZED" ] && return
	d=$(num "$(conf_get doze_delay)"); [ -n "$d" ] || d=5
	if [ $(( $(now_s) - $(cat "$OFF_SINCE") )) -ge $((d * 60)) ]; then
		idle_cmd force-idle deep && touch "$DOZED"
	fi
}
undoze() { [ -f "$DOZED" ] && { idle_cmd unforce; rm -f "$DOZED"; }; }

# --- battery stats since unplug: drain per hour with screen on / off
charging() {
	case "$(cat "$BAT/status" 2>/dev/null)" in Charging|Full) return 0;; esac
	return 1
}
stats_get() { sed -n "s/^$1=//p" "$STATS" 2>/dev/null | tail -n 1; }
stats_tick() {
	cap=$(read_int "$BAT/capacity"); [ -n "$cap" ] || return
	t=$(now_s)
	if charging || [ ! -f "$STATS" ]; then
		printf 'since=%s\nlast_t=%s\nlast_cap=%s\non_s=0\noff_s=0\non_drop=0\noff_drop=0\n' "$t" "$t" "$cap" > "$STATS"
		return
	fi
	lt=$(stats_get last_t); lc=$(stats_get last_cap)
	on_s=$(stats_get on_s); off_s=$(stats_get off_s); on_d=$(stats_get on_drop); off_d=$(stats_get off_drop)
	dt=$((t - lt)); [ "$dt" -lt 0 ] && dt=0; [ "$dt" -gt 86400 ] && dt=0   # clock jump
	dc=$((lc - cap)); [ "$dc" -lt 0 ] && dc=0
	if screen_on; then on_s=$((on_s + dt)); on_d=$((on_d + dc))
	else off_s=$((off_s + dt)); off_d=$((off_d + dc)); fi
	printf 'since=%s\nlast_t=%s\nlast_cap=%s\non_s=%s\noff_s=%s\non_drop=%s\noff_drop=%s\n' \
		"$(stats_get since)" "$t" "$cap" "$on_s" "$off_s" "$on_d" "$off_d" > "$STATS"
}
# percent of time in deep sleep since boot (boottime vs monotonic clock)
deep_sleep_pct() {
	b=$(cut -d' ' -f1 /proc/uptime 2>/dev/null)
	m=$(awk '/^now at/ {print $3; exit}' /proc/timer_list 2>/dev/null)
	[ -n "$b" ] && [ -n "$m" ] || return
	awk -v b="$b" -v m="$m" 'BEGIN { if (b > 0) { p = (b - m / 1e9) * 100 / b; if (p < 0) p = 0; printf "%.0f", p } }'
}

# highest available frequency <= pct% of the stock maximum
target_freq() {
	p=$1; pct=$2
	max=$(read_int "$p/cpuinfo_max_freq"); [ -n "$max" ] || return 1
	want=$((max * pct / 100))
	best=""
	for f in $(cat "$p/scaling_available_frequencies" 2>/dev/null); do
		f=$(num "$f"); [ -n "$f" ] || continue
		if [ "$f" -le "$want" ] && { [ -z "$best" ] || [ "$f" -gt "$best" ]; }; then best=$f; fi
	done
	[ -n "$best" ] || best=$(read_int "$p/cpuinfo_min_freq")
	[ -n "$best" ] || return 1
	echo "$best"
}

# remember a stock value once, then write ours
save_write() {
	file=$1; key=$2; val=$3
	[ -f "$file" ] || return
	[ -f "$DIR/orig_$key" ] || cat "$file" > "$DIR/orig_$key" 2>/dev/null
	[ "$(cat "$file" 2>/dev/null)" = "$val" ] || echo "$val" > "$file" 2>/dev/null
}

restore() {
	for f in "$DIR"/orig_*; do
		[ -f "$f" ] || continue
		key=${f##*/orig_}
		case "$key" in
		min_policy*) t=$CPU/${key#min_}/scaling_min_freq ;;
		max_policy*) t=$CPU/${key#max_}/scaling_max_freq ;;
		uclamp_min)  t=$CG/cpu.uclamp.min ;;
		uclamp_ls)   t=$CG/cpu.uclamp.latency_sensitive ;;
		gpu_min)     t=$GPU/min_freq ;;
		gpu_max)     t=$GPU/max_freq ;;
		*) rm -f "$f"; continue ;;
		esac
		echo "$(cat "$f")" > "$t" 2>/dev/null
		rm -f "$f"
	done
	rm -f "$APPLIED"
}

# highest GPU frequency <= pct% of the GPU maximum (devfreq)
gpu_target() {
	[ -n "$GPU" ] && [ -f "$GPU/available_frequencies" ] || return 1
	top=0
	for f in $(cat "$GPU/available_frequencies"); do f=$(num "$f"); [ -n "$f" ] && [ "$f" -gt "$top" ] && top=$f; done
	[ "$top" -gt 0 ] || return 1
	want=$((top / 100 * $1)); best=""
	for f in $(cat "$GPU/available_frequencies"); do
		f=$(num "$f"); [ -n "$f" ] || continue
		if [ "$f" -le "$want" ] && { [ -z "$best" ] || [ "$f" -gt "$best" ]; }; then best=$f; fi
	done
	[ -n "$best" ] && echo "$best"
}

apply_performance() {
	lvl=$(num "$(conf_get level)"); [ -n "$lvl" ] || lvl=70
	uc=$(num "$(conf_get uclamp)"); [ -n "$uc" ] || uc=30
	for p in $(policies); do
		t=$(target_freq "$p" "$lvl") || continue
		save_write "$p/scaling_min_freq" "min_$(basename "$p")" "$t"
	done
	save_write "$CG/cpu.uclamp.min" uclamp_min "$uc"
	save_write "$CG/cpu.uclamp.latency_sensitive" uclamp_ls 1
	if [ "$(conf_get gpu)" = "1" ] && t=$(gpu_target "$lvl"); then
		save_write "$GPU/min_freq" gpu_min "$t"
	fi
}

apply_battery() {
	cap=$(num "$(conf_get cap)"); [ -n "$cap" ] || cap=70
	# little cores keep their full speed: cap only the clusters faster than the slowest one
	low=""
	for p in $(policies); do
		m=$(read_int "$p/cpuinfo_max_freq"); [ -n "$m" ] || continue
		if [ -z "$low" ] || [ "$m" -lt "$low" ]; then low=$m; fi
	done
	for p in $(policies); do
		m=$(read_int "$p/cpuinfo_max_freq"); [ -n "$m" ] || continue
		[ "$m" -gt "$low" ] || continue
		t=$(target_freq "$p" "$cap") || continue
		save_write "$p/scaling_max_freq" "max_$(basename "$p")" "$t"
	done
	# every cluster may rest at its lowest speed (undo raised minimums)
	for p in $(policies); do
		lo=$(read_int "$p/cpuinfo_min_freq"); [ -n "$lo" ] || continue
		save_write "$p/scaling_min_freq" "min_$(basename "$p")" "$lo"
	done
	save_write "$CG/cpu.uclamp.min" uclamp_min 0
	save_write "$CG/cpu.uclamp.latency_sensitive" uclamp_ls 0
	if [ "$(conf_get gpu)" = "1" ] && t=$(gpu_target "$(num "$(conf_get gpu_cap)")"); then
		save_write "$GPU/max_freq" gpu_max "$t"
	fi
}

# switch to a profile; balanced = stock
apply_profile() {
	want=$1
	cur=$(cat "$APPLIED" 2>/dev/null)
	[ "$cur" = "$want" ] || [ -z "$cur" ] || restore
	case "$want" in
	performance) apply_performance; echo performance > "$APPLIED" ;;
	battery)     apply_battery; echo battery > "$APPLIED" ;;
	*)           [ -n "$cur" ] && restore ;;
	esac
}

update_description() {
	PROP=${MODDIR:-/data/adb/modules/robinhood_performance}/module.prop
	[ -f "$PROP" ] || return
	m=$(conf_get mode); a=$(cat "$APPLIED" 2>/dev/null); [ -n "$a" ] || a=balanced
	case "$a" in battery) e="🔋 Battery";; performance) e="🚀 Performance";; *) e="⚖️ Balanced";; esac
	case "$m" in
	smart)  d="🧠 Smart: $e ($(cat "$REASON" 2>/dev/null))" ;;
	manual) d="✋ Manual: $e" ;;
	*)      d="💤 Off: stock CPU" ;;
	esac
	[ -f "$HOT" ] && d="$d · 🌡️ hot"
	sed -i "s|^description=.*|description=$d|" "$PROP"
}

# back to stock: CPU, GPU, uclamp, refresh rate, Doze
stop_all() { restore; restore_refresh; undoze; rm -f "$SCREEN"; }

tick() {
	if shutting_down; then stop_all; echo shutdown > "$REASON"; return; fi
	stats_tick
	doze_tick
	mode=$(conf_get mode)
	tmax=$(num "$(conf_get max_temp)"); [ -n "$tmax" ] || tmax=45
	temp=$(read_int "$BAT/temp")   # tenths of °C
	if [ -n "$temp" ]; then
		if [ "$temp" -ge $((tmax * 10)) ]; then touch "$HOT"
		elif [ -f "$HOT" ] && [ "$temp" -le $(((tmax - 3) * 10)) ]; then rm -f "$HOT"
		fi
	fi

	want=balanced; why=""
	case "$mode" in
	manual)
		want=$(conf_get profile)
		case "$want" in battery|performance) ;; *) want=balanced ;; esac
		why=manual
		;;
	smart)
		if screen_on; then
			rm -f "$SCREEN"
			fg=$(foreground_pkg)
			if [ -n "$fg" ] && in_list games "$fg"; then want=performance; why="game"
			elif [ -n "$fg" ] && in_list reading "$fg"; then want=battery; why="reading"
			else want=balanced; why="other"
			fi
		else
			touch "$SCREEN"; want=battery; why="screen off"
		fi
		;;
	*) rm -f "$SCREEN" ;;
	esac
	if [ "$want" = performance ] && [ -f "$HOT" ]; then want=balanced; why="$why, hot"; fi
	echo "$why" > "$REASON"
	apply_profile "$want"
	# refresh rate follows the app type in Smart mode (screen off: leave it)
	if [ "$mode" = smart ] && [ "$(conf_get refresh)" = "1" ]; then
		case "$why" in
		reading*) set_refresh "$(num "$(conf_get refresh_low)")" ;;
		game*)    set_refresh "$(num "$(conf_get refresh_high)")" ;;
		other*)   restore_refresh ;;
		esac
	else
		restore_refresh
	fi
	update_description
}

case "$1" in
status)
	echo "mode=$(conf_get mode)"
	echo "profile=$(conf_get profile)"
	a=$(cat "$APPLIED" 2>/dev/null); echo "applied=${a:-balanced}"
	echo "reason=$(cat "$REASON" 2>/dev/null)"
	echo "level=$(conf_get level)"
	echo "uclamp=$(conf_get uclamp)"
	echo "cap=$(conf_get cap)"
	echo "max_temp=$(conf_get max_temp)"
	echo "games=$(conf_get games)"
	echo "reading=$(conf_get reading)"
	echo "active=$([ "$a" = performance ] && echo 1 || echo 0)"
	echo "hot=$([ -f "$HOT" ] && echo 1 || echo 0)"
	echo "temp=$(read_int "$BAT/temp")"
	echo "uclamp_now=$(cat "$CG/cpu.uclamp.min" 2>/dev/null)"
	echo "foreground=$(foreground_pkg)"
	echo "kernel=$(uname -r)"
	for k in gpu gpu_cap refresh refresh_low refresh_high doze doze_delay; do echo "$k=$(conf_get $k)"; done
	echo "gpu_node=$([ -n "$GPU" ] && [ -f "$GPU/available_frequencies" ] && echo 1 || echo 0)"
	[ -n "$GPU" ] && echo "gpu_now=$(read_int "$GPU/cur_freq") $(read_int "$GPU/min_freq") $(read_int "$GPU/max_freq")"
	echo "refresh_now=$(cat "$DIR/rr_now" 2>/dev/null)"
	echo "dozed=$([ -f "$DOZED" ] && echo 1 || echo 0)"
	echo "charging=$(charging && echo 1 || echo 0)"
	for k in since on_s off_s on_drop off_drop; do echo "st_$k=$(stats_get $k)"; done
	echo "now=$(now_s)"
	echo "deep_sleep=$(deep_sleep_pct)"
	for p in $(policies); do
		n=$(basename "$p")
		echo "cpu_$n=$(read_int "$p/scaling_cur_freq") $(read_int "$p/scaling_min_freq") $(read_int "$p/scaling_max_freq") $(read_int "$p/cpuinfo_max_freq")"
	done
	;;
mode)
	case "$2" in off|smart|manual) ;; *) exit 1 ;; esac
	conf_set mode "$2"; tick ;;
profile)
	case "$2" in battery|balanced|performance) ;; *) exit 1 ;; esac
	conf_set profile "$2"; tick ;;
set)
	case "$2" in
	level) [ -n "$(num "$3")" ] && [ "$3" -ge 30 ] && [ "$3" -le 100 ] || exit 1 ;;
	uclamp) [ -n "$(num "$3")" ] && [ "$3" -ge 0 ] && [ "$3" -le 80 ] || exit 1 ;;
	cap) [ -n "$(num "$3")" ] && [ "$3" -ge 40 ] && [ "$3" -le 100 ] || exit 1 ;;
	gpu_cap) [ -n "$(num "$3")" ] && [ "$3" -ge 30 ] && [ "$3" -le 100 ] || exit 1 ;;
	gpu|refresh|doze) [ "$3" = 1 ] || [ "$3" = 0 ] || exit 1 ;;
	refresh_low) case "$3" in 30|40|48|50|60|90) ;; *) exit 1;; esac ;;
	refresh_high) case "$3" in 60|90|120|144) ;; *) exit 1;; esac ;;
	doze_delay) [ -n "$(num "$3")" ] && [ "$3" -ge 1 ] && [ "$3" -le 60 ] || exit 1 ;;
	max_temp) [ -n "$(num "$3")" ] && [ "$3" -ge 35 ] && [ "$3" -le 50 ] || exit 1 ;;
	games|reading) case "$3" in *[!a-zA-Z0-9_.,]*) exit 1;; esac ;;
	*) exit 1 ;;
	esac
	conf_set "$2" "$3"
	# new values: re-apply the current profile from stock
	case "$2" in level|uclamp|cap|gpu|gpu_cap) restore ;; esac
	case "$2" in refresh|refresh_low|refresh_high) restore_refresh ;; esac
	[ "$2" = doze ] && [ "$3" = 0 ] && undoze
	tick ;;
tick)    tick ;;
restore) restore; update_description ;;
stop)    stop_all; update_description ;;
apps)    pm list packages -3 2>/dev/null | sed 's/^package://' | sort ;;
*) echo "usage: $0 status|mode <off|smart|manual>|profile <battery|balanced|performance>|set <key> <value>|tick|restore|stop|apps"; exit 1 ;;
esac
