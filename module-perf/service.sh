#!/system/bin/sh
# Robinhood Performance: watch the screen and the foreground app, apply the profile.
MODDIR=${0%/*}
export MODDIR

until [ "$(getprop sys.boot_completed)" = "1" ]; do sleep 5; done
sleep 20

DIR=/data/adb/robinhood_perf
PIDF=$DIR/watch.pid
mkdir -p "$DIR"
if [ -f "$PIDF" ] && kill -0 "$(cat $PIDF)" 2>/dev/null; then exit 0; fi
echo $$ > "$PIDF"

# a reboot always starts from stock values (and gives back a refresh rate
# or Doze state left over if the phone lost power)
rm -f "$DIR"/orig_* "$DIR/active" "$DIR/applied" "$DIR/hot" "$DIR/screen_off" "$DIR/off_since"
sh "$MODDIR/perf.sh" stop >/dev/null 2>&1

# Reboot / power off: everything back to stock before the phone turns off
on_exit() { sh "$MODDIR/perf.sh" stop >/dev/null 2>&1; rm -f "$PIDF"; exit 0; }
trap on_exit TERM INT HUP

while true; do
	if [ -n "$(getprop sys.shutdown.requested)" ] || [ -n "$(getprop sys.powerctl)" ]; then on_exit; fi
	sh "$MODDIR/perf.sh" tick >/dev/null 2>&1
	if [ -f "$DIR/screen_off" ]; then sleep 10 & wait $!
	elif [ "$(sed -n 's/^mode=//p' $DIR/config 2>/dev/null | tail -n 1)" = off ]; then sleep 10 & wait $!
	else sleep 3 & wait $!
	fi
done
