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

### Kernel choice: the ROM's kernel modules decide (HyperOS or AOSP kernel)
# The ROM's vendor modules decide: HyperOS ships stock GKI modules
# (vermagic 6.6.x-android15-...), AOSP ROMs ship their own build.
rh_slot() {
  local s;
  s=$(getprop ro.boot.slot_suffix 2>/dev/null);
  [ "$s" ] || s=$(sed -n 's/.*androidboot.slot_suffix=\([^ ]*\).*/\1/p' /proc/cmdline 2>/dev/null);
  echo "$s";
}

rh_ko_vermagic() {
  local ko;
  ko=$(ls $1/*.ko 2>/dev/null | head -n1);
  [ "$ko" ] && grep -a -o -m1 'vermagic=[^ ]*' "$ko" | head -n1 | cut -d= -f2;
}

# vermagic of the ROM's vendor_dlkm modules (never the recovery's own modules)
rh_vermagic() {
  local dev real mp v mnt=/tmp/rh_vendor_dlkm;
  if [ "$BOOTMODE" = true ]; then
    # booted (Kernel Flasher, root manager): the ROM's vendor_dlkm is mounted
    for mp in /vendor_dlkm/lib/modules /vendor/vendor_dlkm/lib/modules; do
      v=$(rh_ko_vermagic $mp);
      [ "$v" ] && { echo "$v"; return; };
    done;
  fi;
  # recovery / sideload: read the ROM's vendor_dlkm partition itself
  for dev in /dev/block/mapper/vendor_dlkm$(rh_slot) /dev/block/mapper/vendor_dlkm; do
    [ -e "$dev" ] || continue;
    real=$(readlink -f $dev);
    mp=$(awk -v a="$dev" -v b="$real" '$1==a || $1==b {print $2; exit}' /proc/mounts);
    if [ "$mp" ]; then
      v=$(rh_ko_vermagic $mp/lib/modules);
    else
      mkdir -p $mnt;
      mount -o ro -t erofs $dev $mnt 2>/dev/null || mount -o ro $dev $mnt 2>/dev/null || continue;
      v=$(rh_ko_vermagic $mnt/lib/modules);
      umount $mnt 2>/dev/null;
    fi;
    [ "$v" ] && { echo "$v"; return; };
  done;
}

rh_is_hyperos() {
  local f;
  [ "$(getprop ro.mi.os.version.name 2>/dev/null)" ] && return 0;
  for f in /system/build.prop /system/system/build.prop /system_root/system/build.prop /product/etc/build.prop; do
    [ -f $f ] && grep -q -E '^ro\.(mi\.os\.version|miui\.ui\.version)' $f && return 0;
  done;
  return 1;
}

VERMAGIC=$(rh_vermagic);
if [ "$VERMAGIC" ]; then
  # stock GKI modules (HyperOS, and AOSP ROMs that keep the stock kernel) or AOSP ROM modules
  case "$VERMAGIC" in 6.6.*-android15-*) TYPE=hyperos;; *) TYPE=aosp;; esac;
  SUB=$(echo "$VERMAGIC" | sed -n 's/^6\.6\.\([0-9]*\).*/\1/p');
  ui_print " " "Kernel modules: $VERMAGIC";
elif rh_is_hyperos; then
  TYPE=hyperos;
  ui_print " " "Kernel modules: not readable (HyperOS ROM)";
else
  TYPE=;
  ui_print " " "Kernel modules: not readable";
fi;

if [ -d $AKHOME/kernels ]; then
  # one zip, two kernels: pick the one that matches the ROM's kernel modules
  [ "$TYPE" ] || abort "Could not read the ROM's kernel modules. Nothing flashed.";
  KSUB=$(cat $AKHOME/kernels/$TYPE/sublevel 2>/dev/null);
  if [ "$TYPE" = hyperos ]; then
    ui_print "Type: stock kernel modules -> HyperOS kernel (6.6.$KSUB)";
  else
    ui_print "Type: AOSP ROM kernel modules -> AOSP kernel (6.6.$KSUB)";
  fi;
  if [ "$SUB" ] && [ "$KSUB" ] && [ "$SUB" -gt "$KSUB" ]; then
    abort "Kernel modules are 6.6.$SUB, newer than this kernel (6.6.$KSUB). Nothing flashed.";
  fi;
  cp -f $AKHOME/kernels/$TYPE/Image $AKHOME/Image || abort "Kernel image missing. Nothing flashed.";
  rm -rf $AKHOME/kernels;
else
  # single-kernel zip: refuse a ROM with the other type of kernel modules
  ZIP_ROM=$(cat $AKHOME/variant 2>/dev/null);
  KSUB=$(cat $AKHOME/sublevel 2>/dev/null);
  if [ "$TYPE" ] && [ "$ZIP_ROM" ] && [ "$TYPE" != "$ZIP_ROM" ]; then
    if [ "$ZIP_ROM" = aosp ]; then
      abort "This ROM uses stock kernel modules: flash the HyperOS zip. Nothing flashed.";
    else
      abort "This ROM uses AOSP kernel modules: flash the AOSP zip. Nothing flashed.";
    fi;
  fi;
  if [ "$SUB" ] && [ "$KSUB" ] && [ "$SUB" -gt "$KSUB" ]; then
    abort "Kernel modules are 6.6.$SUB, newer than this kernel (6.6.$KSUB). Nothing flashed.";
  fi;
fi;
ui_print " ";

# boot install: replace only the kernel Image, keep ramdisk and vendor modules
split_boot;
flash_boot;
## end boot install
