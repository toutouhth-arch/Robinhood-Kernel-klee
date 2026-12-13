#!/system/bin/sh
# KernelSU / Magisk "Action" button: off -> smart -> manual -> off
MODDIR=${0%/*}
export MODDIR
P="sh $MODDIR/perf.sh"
get() { $P status | sed -n "s/^$1=//p"; }
case "$(get mode)" in
off) $P mode smart ;;
smart) $P mode manual ;;
*) $P mode off ;;
esac
case "$(get applied)" in
battery) prof="🔋 Battery" ;;
performance) prof="🚀 Performance" ;;
*) prof="⚖️ Balanced" ;;
esac
case "$(get mode)" in
smart)  echo "🧠 Smart: games = Performance, reading = Battery, screen off = Battery"
        echo "Now: $prof ($(get reason))" ;;
manual) echo "✋ Manual: $prof (change it in the WebUI)" ;;
*)      echo "💤 Off: stock CPU" ;;
esac
[ "$(get hot)" = "1" ] && echo "🌡️ Hot: performance paused above $(get max_temp)°C"
echo "More options: open the module's WebUI in KernelSU"
