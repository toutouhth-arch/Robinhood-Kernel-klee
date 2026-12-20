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
	gpu_min|gpu_max) G=$(ls -d /sys/class/devfreq/*mali* /sys/class/devfreq/*gpu* 2>/dev/null | head -n 1); t=$G/${k#gpu_}_freq ;;
	*) continue ;;
	esac
	cat "$f" > "$t" 2>/dev/null
done
# refresh rate and Doze back to the ROM's own
for f in $D/rr_system.* $D/rr_secure.*; do
	[ -f "$f" ] || continue
	k=${f##*/rr_}; ns=${k%%.*}; key=${k#*.}; v=$(cat "$f")
	if [ "$v" = null ] || [ -z "$v" ]; then settings delete "$ns" "$key"; else settings put "$ns" "$key" "$v"; fi
done
[ -f $D/dozed ] && dumpsys deviceidle unforce
rm -rf $D
