#!/system/bin/sh
# Robinhood Control: after boot, watch charger and battery; give charging back at shutdown.
MODDIR=${0%/*}
export MODDIR

until [ "$(getprop sys.boot_completed)" = "1" ]; do sleep 5; done
sleep 20

# SuSFS: Robinhood Kernel has a short version name, so KernelSU-Next cannot
# read the KMI from it. Turn on SuSFS auto-load once with the right KMI.
# If the user turns it off later in KernelSU-Next, it stays off.
KSUD=/data/adb/ksud
SUSFS_DONE=/data/adb/robinhood/susfs_setup
mkdir -p /data/adb/robinhood
if [ ! -f "$SUSFS_DONE" ] && [ -x "$KSUD" ] && "$KSUD" susfs autoload status >/dev/null 2>&1; then
	case "$(uname -r)" in
	6.6.*)
		if "$KSUD" susfs autoload enable --kmi android15-6.6 >/dev/null 2>&1; then
			"$KSUD" susfs load --kmi android15-6.6 >/dev/null 2>&1
			touch "$SUSFS_DONE"
		fi
		;;
	esac
fi

# Never run two watchers
PIDF=/data/adb/robinhood/guard.pid
if [ -f "$PIDF" ] && kill -0 "$(cat $PIDF)" 2>/dev/null; then exit 0; fi
echo $$ > "$PIDF"

# Reboot / power off: give charging back before the phone turns off
on_exit() { sh "$MODDIR/rh.sh" release >/dev/null 2>&1; rm -f "$PIDF"; exit 0; }
trap on_exit TERM INT HUP

while true; do
	if [ -n "$(getprop sys.shutdown.requested)" ] || [ -n "$(getprop sys.powerctl)" ]; then on_exit; fi
	sh "$MODDIR/rh.sh" guard >/dev/null 2>&1
	# Check often only while a charger is connected
	if grep -q 1 /sys/class/power_supply/usb/online /sys/class/power_supply/ac/online 2>/dev/null; then
		sleep 5 & wait $!
	else
		sleep 30 & wait $!
	fi
done
