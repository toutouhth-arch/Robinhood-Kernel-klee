#!/usr/bin/env bash
# Robinhood Kernel - apply Robinhood changes to a GKI workspace.
#
# Usage: scripts/apply.sh <robinhood_repo_dir> <gki_common_dir> <kernel_name> <oplus_compat:y|n> <oplus_project> <power_profile:y|n>
set -euo pipefail

RH="$1"
COMMON="$2"
NAME="$3"
OPLUS="${4:-y}"
OPLUS_PROJECT="${5:-0}"
POWER="${6:-y}"

DEFCONFIG="$COMMON/arch/arm64/configs/gki_defconfig"

echo "==> Robinhood: copying drivers and headers"
mkdir -p "$COMMON/drivers/robinhood" "$COMMON/include/soc/oplus/boot"
cp -v "$RH"/drivers/robinhood/* "$COMMON/drivers/robinhood/"
cp -v "$RH"/include/soc/oplus/boot/* "$COMMON/include/soc/oplus/boot/"

echo "==> Robinhood: hooking Kconfig and Makefile"
if ! grep -q 'drivers/robinhood/Kconfig' "$COMMON/drivers/Kconfig"; then
	# insert before the last "endmenu" of drivers/Kconfig
	tac "$COMMON/drivers/Kconfig" \
		| sed '0,/^endmenu/s//endmenu\nsource "drivers\/robinhood\/Kconfig"\n/' \
		| tac > "$COMMON/drivers/Kconfig.new"
	mv "$COMMON/drivers/Kconfig.new" "$COMMON/drivers/Kconfig"
fi
grep -q 'robinhood/' "$COMMON/drivers/Makefile" || echo 'obj-y += robinhood/' >> "$COMMON/drivers/Makefile"
tail -n 4 "$COMMON/drivers/Kconfig"

echo "==> Robinhood: defconfig"
sed -i -e '/^CONFIG_LOCALVERSION=/d' -e '/CONFIG_LOCALVERSION_AUTO/d' \
	-e '/CONFIG_MODULE_SIG_PROTECT/d' "$DEFCONFIG"
{
	echo ""
	echo "# Robinhood Kernel"
	echo "CONFIG_LOCALVERSION=\"$NAME\""
	echo "# CONFIG_LOCALVERSION_AUTO is not set"
	# Stock GKI modules on the phone are signed with Google's key, not ours.
	echo "# CONFIG_MODULE_SIG_PROTECT is not set"
	if [ "$OPLUS" = "y" ]; then
		echo "CONFIG_ROBINHOOD_OPLUS_COMPAT=y"
		echo "CONFIG_ROBINHOOD_OPLUS_PROJECT=$OPLUS_PROJECT"
	fi
} >> "$DEFCONFIG"
grep -n -E 'LOCALVERSION|ROBINHOOD|MODULE_SIG_PROTECT' "$DEFCONFIG"

if [ "$POWER" = "y" ]; then
	echo "==> Robinhood: power profile (less heat, longer battery)"
	sed -i -e '/CONFIG_RCU_LAZY_DEFAULT_OFF/d' -e '/CONFIG_WQ_POWER_EFFICIENT_DEFAULT/d' \
		-e '/CONFIG_DEFAULT_BBR/d' -e '/CONFIG_DEFAULT_CUBIC/d' "$DEFCONFIG"
	{
		echo ""
		echo "# Robinhood power profile"
		# Lazy RCU: batch RCU callbacks while idle -> fewer CPU wakeups
		echo "# CONFIG_RCU_LAZY_DEFAULT_OFF is not set"
		# Power-efficient workqueues: let the scheduler run kernel work on
		# CPUs that are already awake instead of waking idle (big) cores
		echo "CONFIG_WQ_POWER_EFFICIENT_DEFAULT=y"
		# BBR: fewer retransmits and shorter radio-on time than CUBIC
		echo "CONFIG_DEFAULT_BBR=y"
	} >> "$DEFCONFIG"

	# Write back dirty page cache every 15 s instead of 5 s: fewer storage
	# wakeups. Apps that need durability still call fsync().
	WB="$COMMON/mm/page-writeback.c"
	sed -i 's|^unsigned int dirty_writeback_interval = 5 \* 100;|unsigned int dirty_writeback_interval = 15 * 100;|' "$WB"
	grep -n '^unsigned int dirty_writeback_interval' "$WB"
	grep -q 'dirty_writeback_interval = 15 \* 100' "$WB"
fi

echo "==> Robinhood: keep exports needed by stock klee modules"
# Stock system_dlkm bluetooth.ko (HyperOS) imports
# device_find_any_child, which this LTS no longer keeps in the trimmed
# export list. Without it Bluetooth does not load. Found by kmi_check.py.
LIST="$COMMON/android/abi_gki_aarch64_mtk"
for sym in device_find_any_child; do
	if ! grep -q "^  $sym\$" "$LIST"; then
		echo "  $sym" >> "$LIST"
		echo "added to $(basename "$LIST"): $sym"
	fi
done

echo "==> Robinhood: clean version string (no -dirty)"
sed -i 's/-dirty//g' "$COMMON/scripts/setlocalversion" || true
sed -i 's/check_defconfig//' "$COMMON/build.config.gki" || true

# Short uname: "6.6.89-Robinhood-v1.3" instead of
# "6.6.89-android15-8-g<sha>-Robinhood-v1.3". Wrap setlocalversion and drop
# everything between the kernel version and our name. Stock vendor modules
# still load: with MODVERSIONS the kernel ignores the release part of vermagic.
SLV="$COMMON/scripts/setlocalversion"
if [ -n "$NAME" ] && [ ! -f "$SLV.orig" ]; then
	mv "$SLV" "$SLV.orig"
	cat > "$SLV" <<EOF
#!/bin/sh
out=\$("\$(dirname "\$0")/setlocalversion.orig" "\$@") || exit \$?
name='$NAME'
case "\$out" in
*"\$name"*) echo "\${out%%-*}\${name}\${out#*"\$name"}" ;;
*) echo "\$out" ;;
esac
EOF
	chmod +x "$SLV" "$SLV.orig"
fi

echo "==> Robinhood: done"
