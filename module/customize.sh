#!/system/bin/sh
ui_print "- Robinhood Control v1.9.0 by @dv_Achraf"
DEV=$(getprop ro.product.vendor.device); [ -n "$DEV" ] || DEV=$(getprop ro.product.device)
ui_print "- Device: $DEV"
if [ -e /sys/class/power_supply/battery/smart_chg ]; then
	ui_print "- smart_chg found: bypass charging supported"
else
	ui_print "! smart_chg not found: bypass charging will not work on this ROM"
fi
set_perm_recursive "$MODPATH" 0 0 0755 0644
set_perm "$MODPATH/rh.sh" 0 0 0755
set_perm "$MODPATH/service.sh" 0 0 0755
set_perm "$MODPATH/action.sh" 0 0 0755
