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

# a reboot always starts from stock values
rm -f "$DIR"/orig_* "$DIR/active" "$DIR/applied" "$DIR/hot" "$DIR/screen_off"

while true; do
	sh "$MODDIR/perf.sh" tick >/dev/null 2>&1
	if [ "$(sed -n 's/^mode=//p' $DIR/config 2>/dev/null | tail -n 1)" = off ]; then sleep 15
	elif [ -f "$DIR/screen_off" ]; then sleep 10
	else sleep 3
	fi
done
