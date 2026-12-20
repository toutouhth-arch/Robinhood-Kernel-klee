#!/system/bin/sh
ui_print "- Robinhood Performance v1.9.0 by @dv_Achraf"
DEV=$(getprop ro.product.vendor.device); [ -n "$DEV" ] || DEV=$(getprop ro.product.device)
ui_print "- Device: $DEV"
if ls -d /sys/class/devfreq/*mali* /sys/class/devfreq/*gpu* >/dev/null 2>&1; then
	ui_print "- GPU control: supported"
else
	ui_print "- GPU control: not available on this kernel (CPU profiles still work)"
fi
ui_print "- Mode starts OFF: choose Smart or Manual with the Action button or the WebUI"
set_perm_recursive "$MODPATH" 0 0 0755 0644
set_perm "$MODPATH/perf.sh" 0 0 0755
set_perm "$MODPATH/service.sh" 0 0 0755
set_perm "$MODPATH/action.sh" 0 0 0755
