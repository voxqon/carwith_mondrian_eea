#!/usr/bin/env sh
# Verify installation using the release ZIP and real payload hashes.
set -eu
archive=$1
fixture=$2
[ ! -e "$fixture" ] || { echo "Use a new fixture directory" >&2; exit 1; }
mkdir -p "$fixture"
printf 'nodev\toverlay\nerofs\n' > "$fixture/filesystems"
CW_TEST_FILESYSTEMS="$fixture/filesystems"
export CW_TEST_FILESYSTEMS
has_meta_dependency() { [ -d "$1/system" ] && [ ! -f "$1/skip_mount" ]; }
unzip -Z1 "$archive" > "$fixture/entries"
! grep -Eq '^(system|system_ext|product)/' "$fixture/entries" || exit 1
grep -qx skip_mount "$fixture/entries"

prepare_case() {
  CW_TEST_ADB="$fixture/$1/adb"
  MODPATH="$CW_TEST_ADB/modules_update/carwith_mondrian_eea"
  export CW_TEST_ADB MODPATH
  mkdir -p "$MODPATH"
  unzip -q "$archive" -x 'META-INF/*' -d "$MODPATH"
  printf '\nCW_ADB=$CW_TEST_ADB\nCW_FILESYSTEMS=$CW_TEST_FILESYSTEMS\ncw_check_rom() { return 0; }\n' >> "$MODPATH/lib.sh"
}

install_case() (
  BOOTMODE=true APATCH=false MAGISK_VER_CODE=26400 KSU=false
  [ "$1" != APatch ] || APATCH=true
  ui_print() { printf '%s\n' "$*"; }
  abort() { printf '%s\n' "$*" >&2; exit 1; }
  set_perm() { chmod "$4" "$1"; }
  set_perm_recursive() { return 0; }
  pm() { abort "APK install attempted while staging ZIP"; }
  . "$MODPATH/customize.sh"
)

for manager in Magisk APatch; do
  prepare_case "$manager"
  install_case "$manager"
  [ -f "$MODPATH/skip_mount" ]
  [ ! -e "$MODPATH/payload.sha256" ]
  [ "$(cat "$MODPATH/state/manager")" = "$manager" ]
  [ -x "$MODPATH/service.sh" ]
  ! has_meta_dependency "$MODPATH" || exit 1
  (
    CW_MODDIR=$MODPATH
    . "$MODPATH/lib.sh"
    cw_check_payload
    [ "$(cw_desired)" = off ]
    cw_check_hook
    cw_check_backend
    if [ "$manager" = APatch ]; then
      [ ! -e "$MODPATH/system" ]
      [ -f "$MODPATH/carwith-layer.img" ]
      [ "$(cat "$MODPATH/state/deployment")" = off ]
    else
      [ "$(find "$MODPATH/system" -type f)" = "$MODPATH/system/system_ext/framework/miui.car.server.jar" ]
      [ ! -e "$MODPATH/carwith-layer.img" ]
    fi
  )
  echo "PASS $manager fresh install: private APKs, JAR-only mount and deployment off"

  # Both managers replace the module directory when activating a staged update.
  active="$CW_TEST_ADB/modules/carwith_mondrian_eea"
  mkdir -p "$active/system/product/app/CarWith" "$active/system/product/app/CarLife"
  touch "$active/system/product/app/CarWith/CarWith.apk" "$active/system/product/app/CarLife/CarLife.apk"
  mv "$active" "$fixture/$manager/legacy-module"
  mv "$MODPATH" "$active"
  ! has_meta_dependency "$active" || exit 1
  [ ! -e "$active/system/product" ] && [ ! -e "$active/product" ]
  [ -f "$active/skip_mount" ]
  echo "PASS $manager upgrade: legacy system APK paths absent after directory replacement"
done

for fault in apps/CarWith.apk apps/CarLife.apk framework/miui.car.server.jar carwith-layer.img carwith-layer.sha256; do
  prepare_case "bad-${fault##*/}"
  printf corrupt >> "$MODPATH/$fault"
  if install_case APatch; then echo "Corrupt $fault accepted" >&2; exit 1; fi
  [ ! -d "$CW_TEST_ADB/post-fs-data.d" ]
  echo "PASS checksum rejected $fault before hook registration"
done
