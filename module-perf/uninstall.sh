#!/system/bin/sh
# Give the stock CPU speeds and uclamp back when the module is removed
D=/data/adb/robinhood_perf
CPU=/sys/devices/system/cpu/cpufreq
for f in $D/orig_*; do
	[ -f "$f" ] || continue
	k=${f##*/orig_}
	case "$k" in
	min_policy*) t=$CPU/${k#min_}/scaling_min_freq ;;
	max_policy*) t=$CPU/${k#max_}/scaling_max_freq ;;
	policy*)     t=$CPU/$k/scaling_min_freq ;;
	uclamp_min)  t=/dev/cpuctl/top-app/cpu.uclamp.min ;;
	uclamp_ls)   t=/dev/cpuctl/top-app/cpu.uclamp.latency_sensitive ;;
	*) continue ;;
	esac
	cat "$f" > "$t" 2>/dev/null
done
rm -rf $D
