#!/system/bin/sh

[ "${BOOTMODE:-false}" = true ] || abort "! Install from the Android root manager, not recovery."
if [ "${APATCH:-}" = true ]; then
  CW_INSTALL_MANAGER=APatch
elif [ -n "${MAGISK_VER_CODE:-}" ] && [ "${KSU:-}" != true ]; then
  [ "$MAGISK_VER_CODE" -ge 26400 ] || abort "! Magisk 26.4+ is required."
  CW_INSTALL_MANAGER=Magisk
else
  abort "! Only Magisk and APatch are supported."
fi

CW_MODDIR=$MODPATH
. "$MODPATH/lib.sh"
ui_print "- Checking mondrian EEA / Android 15 / exact framework hashes"
cw_check_rom || abort "! Unsupported target: $CW_ERROR"
ui_print "- Checking original components"
(
  cd "$MODPATH" &&
    sha256sum -c payload.sha256 >/dev/null 2>&1
) || abort "! Payload checksum failed."
cw_check_payload || abort "! Invalid original payload: $CW_ERROR"
if [ "$CW_INSTALL_MANAGER" = Magisk ]; then
  mv "$MODPATH/overlay" "$MODPATH/system" &&
    rm -f "$MODPATH/carwith-layer.img" "$MODPATH/carwith-layer.sha256" ||
    abort "! Cannot stage the Magisk system components."
fi
rm -f "$MODPATH/payload.sha256" || abort "! Cannot remove installation checksums."

set_perm_recursive "$MODPATH" 0 0 0755 0644
for CW_SCRIPT in lib.sh control.sh boot-guard.sh post-mount.sh service.sh action.sh uninstall.sh; do
  set_perm "$MODPATH/$CW_SCRIPT" 0 0 0755
done
mkdir -p "$MODPATH/state" || abort "! Cannot create module state"
set_perm "$MODPATH/state" 0 0 0700
printf '%s\n' "$CW_INSTALL_MANAGER" > "$MODPATH/state/manager" || abort "! Cannot record root manager"
chmod 0600 "$MODPATH/state/manager"
touch "$MODPATH/skip_mount" || abort "! Cannot initialize deployment switch"
if [ "$CW_INSTALL_MANAGER" = APatch ]; then
  cw_write_state mount_mode apatch_overlay || abort "! Cannot record mount mode"
  cw_check_backend || abort "! Native overlay unavailable: $CW_ERROR"
  rm -rf "$MODPATH/overlay" || abort "! Cannot remove the staging files."
fi

# Register one fixed, module-owned early hook; check it before allowing deployment.
CW_HOOK_DIR="$CW_ADB/post-fs-data.d"
mkdir -p "$CW_HOOK_DIR" || abort "! Cannot create common boot hook directory"
CW_HOOK="$CW_HOOK_DIR/${CW_ID}_guard.sh"
cp -f "$MODPATH/boot-guard.sh" "$CW_HOOK" || abort "! Cannot install early validation hook"
set_perm "$CW_HOOK" 0 0 0755
cw_check_hook || abort "! Early validation hook check failed"
if [ "$CW_INSTALL_MANAGER" = APatch ]; then
  cw_write_state deployment on || abort "! Cannot enable automatic deployment"
else
  rm -f "$MODPATH/skip_mount" || abort "! Cannot enable automatic deployment"
fi

ui_print "- Deployment is enabled by default, including module upgrades"
ui_print "- Reboot to load the service JAR and install CarWith and CarLife as system apps"
if [ "$CW_INSTALL_MANAGER" = APatch ]; then
  ui_print "- APatch: the module mounts the components; no MetaModule required"
else
  ui_print "- Magisk: open with WebUI X: Portable (root / ksu.exec permission)"
fi
