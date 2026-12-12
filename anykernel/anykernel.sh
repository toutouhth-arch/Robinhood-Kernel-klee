### AnyKernel3 Ramdisk Mod Script
## osm0sis @ xda-developers
## Robinhood Kernel for POCO X8 Pro / Redmi Turbo 5 (klee) by @dv_Achraf

### AnyKernel setup
# global properties
properties() { '
kernel.string=Robinhood Kernel by @dv_Achraf
do.devicecheck=1
do.modules=0
do.systemless=0
do.cleanup=1
do.cleanuponabort=0
device.name1=klee
device.name2=klee_global
device.name3=klee_eea
device.name4=
device.name5=
supported.versions=
supported.patchlevels=
supported.vendorpatchlevels=
'; } # end properties

### AnyKernel install
## boot shell variables
BLOCK=boot;
IS_SLOT_DEVICE=auto;
RAMDISK_COMPRESSION=auto;
PATCH_VBMETA_FLAG=auto;

# import functions/variables and setup patching - see for reference (DO NOT REMOVE)
. tools/ak3-core.sh;

### Pick the kernel that matches the ROM (HyperOS or AOSP)
# The ROM's vendor modules decide: the kernel must be the same 6.6.x or newer.
rh_slot() {
  local s;
  s=$(getprop ro.boot.slot_suffix 2>/dev/null);
  [ "$s" ] || s=$(sed -n 's/.*androidboot.slot_suffix=\([^ ]*\).*/\1/p' /proc/cmdline 2>/dev/null);
  [ "$s" ] || s=$(sed -n 's/.*androidboot.slot=\([^ ]*\).*/_\1/p' /proc/cmdline 2>/dev/null);
  echo "$s";
}

rh_vermagic() {
  local dir ko dev mnt=/tmp/rh_vendor_dlkm;
  for dir in /vendor_dlkm/lib/modules /vendor/vendor_dlkm/lib/modules /vendor/lib/modules; do
    ko=$(ls $dir/*.ko 2>/dev/null | head -n1);
    [ "$ko" ] && break;
  done;
  if [ -z "$ko" ]; then
    for dev in /dev/block/mapper/vendor_dlkm$(rh_slot) /dev/block/mapper/vendor_dlkm; do
      [ -e "$dev" ] || continue;
      mkdir -p $mnt;
      mount -o ro -t erofs $dev $mnt 2>/dev/null || mount -o ro $dev $mnt 2>/dev/null || continue;
      ko=$(ls $mnt/lib/modules/*.ko 2>/dev/null | head -n1);
      [ "$ko" ] && grep -a -o -m1 'vermagic=[^ ]*' "$ko" | head -n1 | cut -d= -f2;
      umount $mnt 2>/dev/null;
      [ "$ko" ] && return;
    done;
    return;
  fi;
  grep -a -o -m1 'vermagic=[^ ]*' "$ko" | head -n1 | cut -d= -f2;
}

rh_is_hyperos() {
  local f;
  [ "$(getprop ro.mi.os.version.name 2>/dev/null)" ] && return 0;
  for f in /system/build.prop /system/system/build.prop /system_root/system/build.prop /product/etc/build.prop /system_ext/etc/build.prop; do
    [ -f $f ] && grep -q -E '^ro\.(mi\.os\.version|miui\.ui\.version)' $f && return 0;
  done;
  return 1;
}

VERMAGIC=$(rh_vermagic);
SUB_HYPEROS=$(cat $AKHOME/kernels/hyperos/sublevel);
SUB_AOSP=$(cat $AKHOME/kernels/aosp/sublevel);
SUB=$(echo "$VERMAGIC" | sed -n 's/^6\.6\.\([0-9]*\).*/\1/p');
case "$VERMAGIC" in 6.6.*-android15-*) ROM=HyperOS;; *) if rh_is_hyperos; then ROM=HyperOS; else ROM=AOSP; fi;; esac;

if [ "$SUB" ]; then
  ui_print " " "ROM: $ROM" "Vendor modules: $VERMAGIC";
  case "$VERMAGIC" in
    6.6.*-android15-*)
      # Stock HyperOS modules (GKI build)
      [ "$SUB" -le "$SUB_HYPEROS" ] || abort "Vendor modules are 6.6.$SUB, newer than this kernel (6.6.$SUB_HYPEROS). Nothing flashed.";
      VARIANT=hyperos;;
    *)
      # AOSP ROM modules (built from source)
      [ "$SUB" -le "$SUB_AOSP" ] || abort "Vendor modules are 6.6.$SUB, newer than this kernel (6.6.$SUB_AOSP). Nothing flashed.";
      VARIANT=aosp;;
  esac;
else
  # Modules not readable: fall back to the ROM type
  ui_print " " "ROM: $ROM" "Vendor modules: not readable";
  if [ "$ROM" = HyperOS ]; then VARIANT=hyperos; else
    abort "Could not detect the ROM. Nothing flashed.";
  fi;
fi;

if [ "$VARIANT" = hyperos ]; then
  ui_print "Flashing: HyperOS kernel (6.6.$SUB_HYPEROS)" " ";
else
  ui_print "Flashing: AOSP kernel (6.6.$SUB_AOSP)" " ";
fi;
cp -f $AKHOME/kernels/$VARIANT/Image $AKHOME/Image || abort "Kernel image missing. Nothing flashed.";
rm -rf $AKHOME/kernels;

# boot install: replace only the kernel Image, keep ramdisk and vendor modules
split_boot;
flash_boot;
## end boot install
