#!/system/bin/sh

CW_ID=carwith_mondrian_eea
CW_ADB=/data/adb
CW_SYSTEM=
CW_ROM=OS3.0.2.0.VMNEUXM
CW_APK_SHA=23bc945cdca484e8a5e52325ccfa33b91dcd09b540000ee994fc9799b4d1b54d
CW_JAR_SHA=292e38490c907831a0cfde59db383418da34b32d0d102a52ca6ce98e190285f3
CW_CARLIFE_SHA=9d0b7eee4b1a27eda01fb16051cdfe036cb6a5a73bad9294cade1bb725aab82f
CW_CARLIFE_NATIVE_SHA=420c6de2436243a6d09889e1d6e50fae5aea6aa3224e8cd007f6c04053f1ba78
CW_CARWITH_PACKAGE=com.miui.carlink
CW_CARWITH_SECURE_SETTINGS=android.permission.WRITE_SECURE_SETTINGS
CW_CARWITH_SECURE_DISPLAY=android.permission.CAPTURE_SECURE_VIDEO_OUTPUT
CW_CARLIFE_PACKAGE=com.baidu.carlife.xiaomi
CW_APK_PATH=product/app/CarWith/CarWith.apk
CW_CARLIFE_PATH=product/app/CarLife/CarLife.apk
CW_JAR_PATH=system_ext/framework/miui.car.server.jar
CW_FILESYSTEMS=/proc/filesystems
CW_MOUNTINFO=/proc/1/mountinfo

cw_error() {
  CW_ERROR=$1
  return 1
}

cw_root() {
  [ "$(id -u)" = 0 ] || cw_error ROOT_REQUIRED
}

cw_hash_matches() {
  [ -f "$1" ] || return 1
  local result
  result=$(sha256sum "$1" 2>/dev/null) || return 1
  [ "${result%% *}" = "$2" ]
}

cw_check_rom() {
  CW_ERROR=
  [ "$(getprop ro.product.vendor.device)" = mondrian ] || { cw_error DEVICE_MISMATCH; return 1; }
  [ "$(getprop ro.product.mod_device)" = mondrian_eea_global ] || { cw_error REGION_MISMATCH; return 1; }
  [ "$(getprop ro.build.version.sdk)" = 35 ] || { cw_error SDK_MISMATCH; return 1; }
  [ "$(getprop ro.product.cpu.abi)" = arm64-v8a ] || { cw_error ABI_MISMATCH; return 1; }
  [ "$(getprop ro.build.version.incremental)" = "$CW_ROM" ] || { cw_error ROM_MISMATCH; return 1; }
  cw_hash_matches "$CW_SYSTEM/system/framework/framework.jar" 6e961ac72a73285005fc68c87e714a18b910a5cb6bbfc13d6bc120ad350de5d7 ||
    { cw_error FRAMEWORK_MISMATCH; return 1; }
  cw_hash_matches "$CW_SYSTEM/system/framework/services.jar" 5fea9ffbfcd324a11dca6b5cdb15730d5c33dcd98e3e70ce85d7ca031d4bfd1a ||
    { cw_error SERVICES_MISMATCH; return 1; }
  cw_hash_matches "$CW_SYSTEM/system_ext/framework/miui-framework.jar" b69066e56a7f428effaba2ac36e2a0246c8fe2f48e87df705ab0e42562196422 ||
    { cw_error MIUI_FRAMEWORK_MISMATCH; return 1; }
  cw_hash_matches "$CW_SYSTEM/system_ext/framework/miui-services.jar" 101ab36c77214b7b451828b4a53d7ac0a6590c98183f05e3426bf3f490b47cf1 ||
    { cw_error MIUI_SERVICES_MISMATCH; return 1; }
}

cw_check_layer() {
  local layer_sha
  layer_sha=$(cat "$CW_MODDIR/carwith-layer.sha256" 2>/dev/null) || layer_sha=
  cw_hash_matches "$CW_MODDIR/carwith-layer.img" "$layer_sha" || cw_error LAYER_CORRUPT
}

cw_check_system_files() {
  local root="$1" carlife="$1/$CW_CARLIFE_PATH"
  cw_hash_matches "$root/$CW_APK_PATH" "$CW_APK_SHA" || { cw_error APK_CORRUPT; return 1; }
  cw_hash_matches "$root/$CW_JAR_PATH" "$CW_JAR_SHA" || { cw_error JAR_CORRUPT; return 1; }
  cw_hash_matches "$carlife" "$CW_CARLIFE_SHA" || { cw_error CARLIFE_CORRUPT; return 1; }
  (
    cd "${carlife%/*}/lib/arm64" 2>/dev/null &&
      sha256sum -c "$CW_MODDIR/carlife-native.sha256" >/dev/null 2>&1
  ) || { cw_error CARLIFE_LIBS_CORRUPT; return 1; }
}

cw_check_payload() {
  cw_hash_matches "$CW_MODDIR/carlife-native.sha256" "$CW_CARLIFE_NATIVE_SHA" ||
    { cw_error CARLIFE_LIBS_CORRUPT; return 1; }
  if [ -d "$CW_MODDIR/overlay" ]; then
    cw_check_system_files "$CW_MODDIR/overlay"
  elif [ "$(cw_mode)" = apatch_overlay ]; then
    cw_check_layer
  else
    cw_check_system_files "$CW_MODDIR/system"
  fi
}

cw_desired() {
  if [ "$(cw_mode)" = apatch_overlay ]; then
    if [ "$(cat "$CW_MODDIR/state/deployment" 2>/dev/null)" = on ]; then echo on; else echo off; fi
  elif [ -f "$CW_MODDIR/skip_mount" ]; then
    echo off
  else
    echo on
  fi
}

cw_mode() {
  if [ "$(cat "$CW_MODDIR/state/mount_mode" 2>/dev/null)" = apatch_overlay ]; then
    echo apatch_overlay
  else
    echo standard
  fi
}

cw_boot_id() {
  cat /proc/sys/kernel/random/boot_id 2>/dev/null
}

cw_write_state() {
  mkdir -p "$CW_MODDIR/state" || return 1
  chmod 0700 "$CW_MODDIR/state" || return 1
  (
    umask 077
    printf '%s\n' "$2" > "$CW_MODDIR/state/$1.tmp.$$" &&
      mv -f "$CW_MODDIR/state/$1.tmp.$$" "$CW_MODDIR/state/$1"
  )
}

cw_block_mount() {
  touch "$CW_MODDIR/skip_mount" || return 1
  if [ "$(cw_mode)" = apatch_overlay ]; then
    cw_write_state deployment off || return 1
  fi
  cw_write_state guard_reason "$1"
}

cw_guard() {
  # Called by the common post-fs-data hook BEFORE the manager mounts modules.
  [ -f "$CW_MODDIR/module.prop" ] || return 0
  [ -f "$CW_MODDIR/disable" ] && return 0
  [ -f "$CW_MODDIR/remove" ] && return 0
  # APatch's native overlay must never also enter a MetaModule's mount tree.
  if [ "$(cw_mode)" = apatch_overlay ]; then
    touch "$CW_MODDIR/skip_mount" || return 1
  fi
  if [ "$(cw_desired)" = on ]; then
    if ! cw_check_rom || ! cw_check_payload || ! cw_check_backend; then
      cw_block_mount "${CW_ERROR:-VALIDATION_FAILED}" || return 1
    fi
  fi
  rm -f "$CW_MODDIR/state/apps_result" || return 1
  cw_write_state boot_id "$(cw_boot_id)" || return 1
  cw_write_state boot_choice "$(cw_desired)"
}

cw_check_hook() {
  cw_hash_matches "$CW_ADB/post-fs-data.d/${CW_ID}_guard.sh" \
    "$(sha256sum "$CW_MODDIR/boot-guard.sh" 2>/dev/null | cut -d ' ' -f 1)" ||
    { cw_error GUARD_MISSING; return 1; }
  [ -x "$CW_ADB/post-fs-data.d/${CW_ID}_guard.sh" ] ||
    { cw_error GUARD_MISSING; return 1; }
}

cw_update_pending() {
  [ -d "$CW_ADB/modules_update/$CW_ID" ] || [ -f "$CW_MODDIR/update" ]
}

cw_deploy() {
  cw_root || return 1
  [ ! -f "$CW_MODDIR/disable" ] || { cw_error MODULE_DISABLED; return 1; }
  [ ! -f "$CW_MODDIR/remove" ] || { cw_error MODULE_REMOVING; return 1; }
  if cw_update_pending; then cw_error UPDATE_PENDING; return 1; fi
  cw_check_rom && cw_check_payload && cw_check_hook && cw_check_backend || return 1
  if [ "$(cw_mode)" = apatch_overlay ]; then
    touch "$CW_MODDIR/skip_mount" &&
      cw_write_state deployment on || { cw_error WRITE_FAILED; return 1; }
  else
    rm -f "$CW_MODDIR/skip_mount" || { cw_error WRITE_FAILED; return 1; }
  fi
  rm -f "$CW_MODDIR/state/guard_reason"
}

cw_undeploy() {
  cw_root || return 1
  touch "$CW_MODDIR/skip_mount" || { cw_error WRITE_FAILED; return 1; }
  if [ "$(cw_mode)" = apatch_overlay ]; then
    cw_write_state deployment off || { cw_error WRITE_FAILED; return 1; }
  fi
  # An already staged update must not re-enable deployment on the next boot.
  if [ -d "$CW_ADB/modules_update/$CW_ID" ]; then
    touch "$CW_ADB/modules_update/$CW_ID/skip_mount" ||
      { cw_error WRITE_FAILED; return 1; }
    (
      CW_MODDIR="$CW_ADB/modules_update/$CW_ID"
      if [ "$(cw_mode)" = apatch_overlay ]; then cw_write_state deployment off; fi
    ) || { cw_error WRITE_FAILED; return 1; }
  fi
}

cw_manager() {
  if [ -f "$CW_MODDIR/state/manager" ]; then
    cat "$CW_MODDIR/state/manager"
  elif [ "${APATCH:-}" = true ]; then
    echo APatch
  else
    echo Magisk
  fi
}

cw_backend() {
  case "$(cw_manager)" in
    Magisk) echo magisk; return ;;
    APatch)
      # Missing native-mode state must never fall back to third-party mounting.
      if [ "$(cw_mode)" = apatch_overlay ]; then
        if grep -qw overlay "$CW_FILESYSTEMS" && grep -qw erofs "$CW_FILESYSTEMS"; then
          echo apatch_overlay
        else
          echo overlay_unsupported
        fi
        return
      fi
      ;;
  esac
  echo unconfirmed
}

cw_check_backend() {
  case "${1:-$(cw_backend)}" in
    magisk) return 0 ;;
    apatch_overlay)
      [ -r "$CW_MODDIR/carwith-layer.img" ] && [ -r "$CW_MODDIR/carwith-layer.sha256" ] ||
        { cw_error LAYER_CORRUPT; return 1; }
      [ -x "$CW_MODDIR/post-mount.sh" ] ||
        { cw_error OVERLAY_HOOK_MISSING; return 1; }
      ;;
    overlay_unsupported) cw_error OVERLAY_UNSUPPORTED; return 1 ;;
    *) cw_error MOUNT_BACKEND_MISSING; return 1 ;;
  esac
}

cw_overlay_state() {
  [ -r "$CW_MOUNTINFO" ] || { echo unknown; return; }
  awk -v base="$CW_MODDIR/overlay_root" '
    ($5 == "/system_ext/framework" || $5 == "/product/app") &&
    $6 ~ /^ro(,|$)/ && / - overlay / {
      if (index("," $NF ",", ",lowerdir=" substr($5, 2) ":" $5 ",") ||
          index("," $NF ",", ",lowerdir=" base $5 ":" $5 ",")) mounted[$5]=1
    }
    END {
      count = mounted["/system_ext/framework"] + mounted["/product/app"]
      print (count == 2 ? "active" : count == 1 ? "partial" : "missing")
    }
  ' "$CW_MOUNTINFO"
}

cw_overlay_mount() {
  [ "$(cw_mode)" = apatch_overlay ] || return 0
  [ "$(cw_manager)" = APatch ] || return 0
  [ ! -f "$CW_MODDIR/disable" ] && [ ! -f "$CW_MODDIR/remove" ] || return 0
  [ "$(cw_desired)" = on ] || return 0
  # This hook belongs to the boot stage; never replace a live service's files.
  [ "$(getprop sys.boot_completed)" != 1 ] || { cw_error BOOT_STAGE_REQUIRED; return 1; }
  if ! cw_check_rom || ! cw_check_payload || ! cw_check_hook || ! cw_check_backend; then
    cw_block_mount "$CW_ERROR"
    return 1
  fi
  [ "$(cw_overlay_state)" != active ] || return 0
  if [ -e "$CW_SYSTEM/$CW_JAR_PATH" ] ||
     [ -e "$CW_SYSTEM/${CW_APK_PATH%/*}" ] ||
     [ -e "$CW_SYSTEM/${CW_CARLIFE_PATH%/*}" ]; then
    cw_block_mount TARGET_ALREADY_PRESENT
    cw_write_state boot_choice off
    return 1
  fi
  if (
    CW_LAYER="$CW_MODDIR/overlay_root"
    mkdir -p "$CW_LAYER" && chmod 0700 "$CW_LAYER" || exit 1
    cw_overlay_cleanup() {
      cd / || return 1
      [ "${CW_APPS_MOUNTED:-}" != yes ] || umount /product/app
      [ "${CW_FW_MOUNTED:-}" != yes ] || umount /system_ext/framework
      [ "${CW_LAYER_MOUNTED:-}" != yes ] || umount "$CW_LAYER"
    }
    trap cw_overlay_cleanup EXIT
    mount -t erofs -o ro,loop "$CW_MODDIR/carwith-layer.img" "$CW_LAYER" || exit 1
    CW_LAYER_MOUNTED=yes
    cd "$CW_LAYER" || exit 1
    mount -t overlay overlay -o "ro,lowerdir=system_ext/framework:/system_ext/framework" /system_ext/framework || exit 1
    CW_FW_MOUNTED=yes
    mount -t overlay overlay -o "ro,lowerdir=product/app:/product/app" /product/app || exit 1
    CW_APPS_MOUNTED=yes
    # OverlayFS holds the lower mount reference after the staging mount detaches.
    cd / || exit 1
    umount -l "$CW_LAYER" || exit 1
    CW_LAYER_MOUNTED=no
    cw_check_system_files "$CW_SYSTEM" || { echo "$CW_ERROR" >&2; exit 1; }
    trap - EXIT
  ); then
    cw_write_state mount_result OVERLAY_MOUNTED
  else
    cw_block_mount OVERLAY_MOUNT_FAILED
    cw_write_state boot_choice off
    return 1
  fi
}

cw_json_string() {
  # All fields are single-line diagnostics; flatten control characters.
  printf '"'
  printf '%s' "$1" | tr '[:cntrl:]' ' ' | sed 's/\\/\\\\/g; s/"/\\"/g'
  printf '"'
}

cw_field() {
  [ "$CW_FIRST" = yes ] || printf ','
  CW_FIRST=no
  cw_json_string "$1"
  printf ':'
  cw_json_string "$2"
}

cw_package_info() {
  local package="$1" expected="$2" packages system_packages base
  CW_PACKAGE=unknown
  CW_PACKAGE_PATH=
  CW_PACKAGE_KIND=unknown
  CW_PACKAGE_APK=missing
  CW_PACKAGE_ERROR=
  # "pm path" returns an error for both a missing package and an unavailable PM.
  # Keep both output descriptors on a pipe for the Binder call. Android may
  # reject a module-owned log file if it is passed to Package Manager directly.
  if ! packages=$(pm list packages -f --user 0 "$package" 2>&1); then
    CW_PACKAGE_ERROR=$packages
    return 1
  fi
  CW_PACKAGE_PATH=$(printf '%s\n' "$packages" |
    awk -F= -v pkg="$package" '/^package:\// && NF > 1 && $NF == pkg {
      print substr($0, 9, length($0) - 8 - length(pkg) - 1)
      exit
    }')
  if [ -z "$CW_PACKAGE_PATH" ]; then
    CW_PACKAGE=missing
    return 0
  fi
  CW_PACKAGE=installed
  if ! system_packages=$(pm list packages -s --user 0 "$package" 2>&1); then
    CW_PACKAGE_ERROR=$system_packages
    return 1
  fi
  if printf '%s\n' "$system_packages" | grep -Fxq "package:$package"; then
    CW_PACKAGE_KIND=system
  else
    case "$CW_PACKAGE_PATH" in /data/app/*) CW_PACKAGE_KIND=user ;; esac
  fi
  base="$CW_SYSTEM$CW_PACKAGE_PATH"
  CW_PACKAGE_APK=unknown
  if [ -r "$base" ]; then
    CW_PACKAGE_APK=different
    cw_hash_matches "$base" "$expected" && CW_PACKAGE_APK=match
  fi
  return 0
}

cw_apps_requested() {
  local boot_id
  [ -f "$CW_MODDIR/module.prop" ] &&
    [ ! -f "$CW_MODDIR/disable" ] && [ ! -f "$CW_MODDIR/remove" ] &&
    ! cw_update_pending && [ "$(cw_desired)" = on ] &&
    [ "$(cat "$CW_MODDIR/state/boot_choice" 2>/dev/null)" = on ] || return 1
  boot_id=$(cw_boot_id) &&
    [ -n "$boot_id" ] && [ "$(cat "$CW_MODDIR/state/boot_id" 2>/dev/null)" = "$boot_id" ]
}

cw_carwith_permission() {
  local permission="$1" permissions
  if ! permissions=$(dumpsys permissionmgr --package "$CW_CARWITH_PACKAGE" 2>&1); then
    echo unknown
    return
  fi
  printf '%s\n' "$permissions" | awk -v permission="$permission:" '
    $1 == "User:" { owner = ($2 == "0"); in_permissions = 0 }
    owner && $1 == "Permissions:" { found = in_permissions = 1 }
    in_permissions && $1 == permission && $2 == "granted=true," { granted = 1 }
    END { print granted ? "granted" : (found ? "missing" : "unknown") }'
}

cw_check_system_app() {
  cw_package_info "$1" "$2" &&
    [ "$CW_PACKAGE_KIND" = system ] && [ "$CW_PACKAGE_APK" = match ] && return 0
  printf '%s: %s %s (%s) %s\n' "$1" "$CW_PACKAGE_KIND" "$CW_PACKAGE_APK" "$CW_PACKAGE_PATH" "$CW_PACKAGE_ERROR" >&2
  return 1
}

cw_verify_apps() {
  local remaining=90 result=OK
  cw_apps_requested || return 0
  while [ "$(getprop sys.boot_completed)" != 1 ]; do
    cw_apps_requested || return 0
    if [ "$remaining" = 0 ]; then
      cw_write_state apps_result BOOT_INCOMPLETE
      return 1
    fi
    remaining=$((remaining - 1))
    sleep 2
  done
  cw_apps_requested || return 0
  if ! cw_check_system_files "$CW_SYSTEM"; then
    result=$CW_ERROR
  elif ! cw_check_system_app "$CW_CARWITH_PACKAGE" "$CW_APK_SHA"; then
    result=CARWITH_INSTALL_FAILED
  elif ! cw_check_system_app "$CW_CARLIFE_PACKAGE" "$CW_CARLIFE_SHA"; then
    result=CARLIFE_INSTALL_FAILED
  elif [ "$(cw_carwith_permission "$CW_CARWITH_SECURE_DISPLAY")" != granted ]; then
    result=CARWITH_DISPLAY_PERMISSION_FAILED
  elif [ "$(cw_carwith_permission "$CW_CARWITH_SECURE_SETTINGS")" != granted ]; then
    result=CARWITH_PERMISSION_FAILED
  fi
  printf '%s\n' "$result"
  cw_write_state apps_result "$result" && [ "$result" = OK ]
}

cw_status() {
  cw_root || return 1
  local rom_error payload_error hook_error desired boot_choice boot_id pending enabled update
  local apk_state jar_state service_state pkg_state pkg_path service_output app_kind apps_result
  local backend_error backend conflict overlay_state
  local carlife_state carlife_pkg carlife_path carlife_kind
  local carwith_permission=unknown carwith_display_permission=unknown
  rom_error=OK
  cw_check_rom || rom_error=$CW_ERROR
  payload_error=OK
  cw_check_payload || payload_error=$CW_ERROR
  hook_error=OK
  cw_check_hook || hook_error=$CW_ERROR
  desired=$(cw_desired)
  boot_choice=unknown
  boot_id=$(cat "$CW_MODDIR/state/boot_id" 2>/dev/null) || boot_id=
  if [ -n "$boot_id" ] && [ "$boot_id" = "$(cw_boot_id)" ]; then
    boot_choice=$(cat "$CW_MODDIR/state/boot_choice" 2>/dev/null)
  fi
  enabled=yes
  [ -f "$CW_MODDIR/disable" ] && enabled=disabled
  [ -f "$CW_MODDIR/remove" ] && enabled=removing
  update=no
  cw_update_pending && update=yes
  pending=no
  [ "$desired" = "$boot_choice" ] || pending=yes
  [ "$update" = no ] || pending=yes
  if [ "$enabled" != yes ] && [ "$boot_choice" = on ]; then pending=yes; fi
  apps_result=
  if [ "$boot_choice" = on ]; then
    apps_result=$(cat "$CW_MODDIR/state/apps_result" 2>/dev/null) || apps_result=
  fi
  jar_state=missing
  if [ -f "$CW_SYSTEM/system_ext/framework/miui.car.server.jar" ]; then
    jar_state=different
    cw_hash_matches "$CW_SYSTEM/system_ext/framework/miui.car.server.jar" "$CW_JAR_SHA" && jar_state=match
  fi
  service_output=$(service check MiuiCarService 2>/dev/null)
  service_state=unknown
  case "$service_output" in
    *"not found"*) service_state=missing ;;
    *": found"*) service_state=found ;;
  esac
  cw_package_info "$CW_CARWITH_PACKAGE" "$CW_APK_SHA" 2>/dev/null || :
  pkg_state=$CW_PACKAGE pkg_path=$CW_PACKAGE_PATH app_kind=$CW_PACKAGE_KIND apk_state=$CW_PACKAGE_APK
  if [ "$app_kind" = system ] && [ "$apk_state" = match ]; then
    carwith_permission=$(cw_carwith_permission "$CW_CARWITH_SECURE_SETTINGS")
    carwith_display_permission=$(cw_carwith_permission "$CW_CARWITH_SECURE_DISPLAY")
  fi
  cw_package_info "$CW_CARLIFE_PACKAGE" "$CW_CARLIFE_SHA" 2>/dev/null || :
  carlife_pkg=$CW_PACKAGE carlife_path=$CW_PACKAGE_PATH carlife_kind=$CW_PACKAGE_KIND carlife_state=$CW_PACKAGE_APK
  backend=$(cw_backend)
  backend_error=OK
  cw_check_backend "$backend" || backend_error=$CW_ERROR
  conflict=no
  if [ "$backend_error" != OK ] && [ "$jar_state" != missing ]; then conflict=yes; fi
  overlay_state=not_used
  if [ "$(cw_mode)" = apatch_overlay ]; then overlay_state=$(cw_overlay_state); fi
  CW_FIRST=yes
  printf '{'
  cw_field schema 3
  cw_field module_version "$(sed -n 's/^version=//p' "$CW_MODDIR/module.prop" | head -n 1)"
  cw_field manager "$(cw_manager)"
  cw_field mount_backend "$backend"
  cw_field backend_check "$backend_error"
  cw_field mount_conflict "$conflict"
  cw_field overlay_state "$overlay_state"
  cw_field device "$(getprop ro.product.vendor.device)"
  cw_field rom "$(getprop ro.build.version.incremental)"
  cw_field sdk "$(getprop ro.build.version.sdk)"
  cw_field compatibility "$rom_error"
  cw_field payload "$payload_error"
  cw_field guard "$hook_error"
  cw_field guard_reason "$(cat "$CW_MODDIR/state/guard_reason" 2>/dev/null)"
  cw_field enabled "$enabled"
  cw_field update_pending "$update"
  cw_field desired "$desired"
  cw_field boot_choice "$boot_choice"
  cw_field reboot_required "$pending"
  cw_field apk "$apk_state"
  cw_field jar "$jar_state"
  cw_field package "$pkg_state"
  cw_field app_kind "$app_kind"
  cw_field package_path "$pkg_path"
  cw_field carwith_permission "$carwith_permission"
  cw_field carwith_display_permission "$carwith_display_permission"
  cw_field carlife_apk "$carlife_state"
  cw_field carlife_package "$carlife_pkg"
  cw_field carlife_app_kind "$carlife_kind"
  cw_field carlife_package_path "$carlife_path"
  cw_field apps_result "$apps_result"
  cw_field binder "$service_state"
  cw_field selinux "$(getenforce 2>/dev/null)"
  printf '}\n'
}
