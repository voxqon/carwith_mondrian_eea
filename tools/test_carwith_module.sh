#!/usr/bin/env bash
# Host-side fixtures only: no Android device, /data/adb, or system mount is modified.
set -euo pipefail
module=$1
fixture=$2
[ ! -e "$fixture" ] || { echo "Use a new fixture directory" >&2; exit 1; }
. "$module/lib.sh"
CW_ADB="$fixture/adb"
CW_SYSTEM="$fixture/os"
CW_MODDIR="$CW_ADB/modules/$CW_ID"
mkdir -p "$CW_MODDIR" "$CW_ADB/post-fs-data.d"
cp -R "$3/apps" "$3/system" "$CW_MODDIR/"
cp "$module"/*.sh "$module/module.prop" "$module/skip_mount" "$CW_MODDIR/"
cp "$module/boot-guard.sh" "$CW_ADB/post-fs-data.d/${CW_ID}_guard.sh"
chmod 755 "$CW_ADB/post-fs-data.d/${CW_ID}_guard.sh"

# Only platform property/Binder/package services are mocked; payload hashes use
# sha256sum and real original APK/JAR bytes. Core files are separate fixtures.
id() { printf '%s\n' "${FAKE_UID:-0}"; }
getprop() {
  case "$1" in
    ro.product.vendor.device) echo "${FAKE_DEVICE:-mondrian}" ;;
    ro.product.mod_device) echo "${FAKE_REGION:-mondrian_eea_global}" ;;
    ro.build.version.sdk) echo "${FAKE_SDK:-35}" ;;
    ro.product.cpu.abi) echo "${FAKE_ABI:-arm64-v8a}" ;;
    ro.build.version.incremental) echo "${FAKE_ROM:-OS3.0.2.0.VMNEUXM}" ;;
    sys.boot_completed) echo "${FAKE_BOOT_COMPLETED:-1}" ;;
  esac
}
cw_boot_id() { echo "${FAKE_BOOT:-boot-1}"; }
service() { echo "Service MiuiCarService: ${FAKE_BINDER:-not found}"; }
pm() {
  local package="${@: -1}" data size installed
  # Model Binder rejecting file descriptors that point into the module state.
  [ -p /dev/stderr ] || { echo "Failure calling service package: Failed transaction" >&2; return 2; }
  if [ "$1" = grant ]; then
    [ "$*" = "grant --user 0 $CW_CARWITH_PACKAGE $CW_CARWITH_SECURE_SETTINGS" ] || return 1
    echo "$*" >> "$fixture/pm-grants"
    case "${FAKE_GRANT:-success}" in
      fail) echo "Permission denied by fixture" >&2; return 1 ;;
      ignored) return 0 ;;
    esac
    touch "$fixture/carwith-granted"
    return
  fi
  if [ "$1" = install ]; then
    [ "$#" = 6 ] && [ "$1 $2 $3 $5" = "install --user 0 -S" ] || {
      echo "Error: unexpected install arguments: $*" >&2
      return 1
    }
    data="$fixture/incoming.apk"
    cat > "$data"
    size=$(wc -c < "$data")
    [ "$size" = "$6" ] || return 1
    if cw_hash_matches "$data" "$CW_APK_SHA"; then
      package=$CW_CARWITH_PACKAGE
    elif cw_hash_matches "$data" "$CW_CARLIFE_SHA"; then
      package=$CW_CARLIFE_PACKAGE
    else
      return 1
    fi
    printf '%s
' "$package" >> "$fixture/pm-installs"
    if [ "${FAIL_INSTALL:-}" = "$package" ]; then
      echo "Failure [INSTALL_FAILED_TEST]" >&2
      return 1
    fi
    installed="$CW_SYSTEM/data/app/~~base=/$package/base.apk"
    case "$4" in
      -R) [ ! -f "$installed" ] || return 1 ;;
      -r)
        [ "$package" = "$CW_CARLIFE_PACKAGE" ] &&
          cw_hash_matches "$installed" "$CW_CARLIFE_PREVIOUS_SHA" || return 1
        ;;
      *) return 1 ;;
    esac
    mkdir -p "$CW_SYSTEM/data/app/~~base=/$package"
    mv "$data" "$installed"
  else
    [ "${FAIL_PM:-no}" = no ] || return 1
    [ "$1 $2" = "list packages" ] && [ "$4 $5" = "--user 0" ] || return 1
    case "$3" in
      -f)
        echo "package:/data/app/similar/base.apk=$package.similar"
        if [ -f "$CW_SYSTEM/data/app/~~base=/$package/base.apk" ]; then
          echo "package:/data/app/~~base=/$package/base.apk=$package"
        fi
        ;;
      -s)
        [ "${SYSTEM_PACKAGE:-}" != "$package" ] || echo "package:$package"
        ;;
      *) return 1 ;;
    esac
  fi
}
dumpsys() {
  [ "$*" = "permissionmgr --package $CW_CARWITH_PACKAGE" ] && [ -p /dev/stderr ] || return 1
  printf 'App ID: 12345\n  User: 0\n    Permissions:\n'
  if [ -f "$fixture/carwith-granted" ]; then
    printf '      %s: granted=true, flags=[RUNTIME_GRANTED]\n' "$CW_CARWITH_SECURE_SETTINGS"
  fi
  # Another user's grant must never be mistaken for user 0's.
  printf '  User: 10\n    Permissions:\n      %s: granted=true, flags=[RUNTIME_GRANTED]\n' "$CW_CARWITH_SECURE_SETTINGS"
}
sleep() { :; }
getenforce() { echo Enforcing; }

mkdir -p "$CW_SYSTEM/system/framework" "$CW_SYSTEM/system_ext/framework"
for path in \
  system/framework/framework.jar system/framework/services.jar \
  system_ext/framework/miui-framework.jar system_ext/framework/miui-services.jar; do
  printf 'core-fixture:%s\n' "$path" > "$CW_SYSTEM/$path"
done
# Use the supplied target files when available. Otherwise model only this host-side
# file boundary and still run the production comparisons and rejection branches.
sha256sum() {
  local original= expected= path=$1
  case "$1" in
    "$CW_SYSTEM/system/framework/"*) original="${REAL_CORE:-}/system/system_a/${1#"$CW_SYSTEM/"}" ;;
    "$CW_SYSTEM/system_ext/framework/"*)
      case "${1##*/}" in miui-framework.jar|miui-services.jar)
        original="${REAL_CORE:-}/system_ext/system_ext_a/framework/${1##*/}" ;;
      esac ;;
  esac
  if [ -n "$original" ] && [ "${CORRUPT_CORE:-}" != "${1##*/}" ]; then
    if [ -n "${REAL_CORE:-}" ]; then
      command sha256sum "$original"
      return
    fi
    case "${path#"$CW_SYSTEM/"}" in
      system/framework/framework.jar) expected=6e961ac72a73285005fc68c87e714a18b910a5cb6bbfc13d6bc120ad350de5d7 ;;
      system/framework/services.jar) expected=5fea9ffbfcd324a11dca6b5cdb15730d5c33dcd98e3e70ce85d7ca031d4bfd1a ;;
      system_ext/framework/miui-framework.jar) expected=b69066e56a7f428effaba2ac36e2a0246c8fe2f48e87df705ab0e42562196422 ;;
      system_ext/framework/miui-services.jar) expected=101ab36c77214b7b451828b4a53d7ac0a6590c98183f05e3426bf3f490b47cf1 ;;
    esac
    printf '%s  %s
' "$expected" "$path"
  else
    command sha256sum "$@"
  fi
}

passed=0
ok() { passed=$((passed + 1)); echo "PASS $1"; }
expect_error() {
  local expected=$1
  shift
  if "$@"; then echo "Unexpected success: $expected" >&2; exit 1; fi
  [ "$CW_ERROR" = "$expected" ] || { echo "Expected $expected, got $CW_ERROR" >&2; exit 1; }
  ok "$expected"
}
assert_status() {
  cw_status > "$fixture/status.json"
  # Use a real JSON parser to validate the shell emitter.
  STATUS_FILE="$fixture/status.json" "$PYTHON_EXE" -c \
    'import json,os,sys; s=json.load(open(os.environ["STATUS_FILE"])); assert s[sys.argv[1]]==sys.argv[2],s' "$1" "$2"
}

cw_check_rom
cw_check_payload
cw_check_hook
ok "target and original payload hashes"
cw_guard
cw_install_apps
[ ! -e "$fixture/pm-installs" ]
[ ! -e "$fixture/pm-grants" ]
assert_status reboot_required no
assert_status desired off
assert_status package missing
ok "initial boot remains undeployed and does not install APKs"
cw_deploy
assert_status desired on
assert_status reboot_required yes
cw_install_apps
[ ! -e "$fixture/pm-installs" ]
ok "deploy waits for a guarded boot"
cw_undeploy
assert_status reboot_required no
ok "undo before reboot restores prior choice"
cw_deploy
FAKE_BOOT=boot-2
cw_guard
if cw_install_apps; then echo "Installed without mounted JAR" >&2; exit 1; fi
assert_status apps_result JAR_NOT_MOUNTED
[ ! -e "$fixture/pm-installs" ]
cp "$CW_MODDIR/system/system_ext/framework/miui.car.server.jar" "$CW_SYSTEM/system_ext/framework/"
if FAKE_BOOT_COMPLETED=0 cw_install_apps; then echo "Incomplete boot accepted" >&2; exit 1; fi
assert_status apps_result BOOT_INCOMPLETE
[ ! -e "$fixture/pm-installs" ]
if FAIL_PM=yes cw_install_apps; then echo "Unavailable Package Manager accepted" >&2; exit 1; fi
[ ! -e "$fixture/pm-installs" ]
ok "JAR, complete boot and available Package Manager required"
if FAIL_INSTALL="$CW_CARLIFE_PACKAGE" cw_install_apps > "$fixture/apps.log" 2>&1; then echo "Failed install accepted" >&2; exit 1; fi
assert_status apps_result CARLIFE_INSTALL_FAILED
assert_status carlife_package missing
assert_status apk match
assert_status carwith_permission granted
grep -F "$CW_CARLIFE_PACKAGE: install failed" "$fixture/apps.log"
grep -F 'Failure [INSTALL_FAILED_TEST]' "$fixture/apps.log"
ok "CarLife install failure records PM output and still allows CarWith to install"
cw_install_apps > "$fixture/apps.log" 2>&1
FAKE_BINDER=found
assert_status apk match
assert_status jar match
assert_status app_kind user
assert_status binder found
assert_status carlife_apk match
assert_status carlife_package installed
assert_status carlife_app_kind user
assert_status package_path "/data/app/~~base=/$CW_CARWITH_PACKAGE/base.apk"
assert_status reboot_required no
assert_status apps_result OK
cp "$fixture/status.json" "$fixture/running-status.json"
[ "$(wc -l < "$fixture/pm-installs")" = 3 ]
cw_install_apps
[ "$(wc -l < "$fixture/pm-installs")" = 3 ]
[ "$(wc -l < "$fixture/pm-grants")" = 1 ]
ok "both signed APKs install as ordinary apps and repeated boots do not reinstall"
rm "$fixture/carwith-granted"
if FAKE_GRANT=fail cw_install_apps > "$fixture/apps.log" 2>&1; then echo "Failed grant accepted" >&2; exit 1; fi
assert_status apps_result CARWITH_PERMISSION_FAILED
assert_status carwith_permission missing
grep -F 'Permission denied by fixture' "$fixture/apps.log"
if FAKE_GRANT=ignored cw_install_apps > "$fixture/apps.log" 2>&1; then echo "Unverified grant accepted" >&2; exit 1; fi
assert_status apps_result CARWITH_PERMISSION_FAILED
assert_status carwith_permission missing
cw_install_apps
assert_status apps_result OK
assert_status carwith_permission granted
ok "permission denial and silent failure block readiness until the grant is verified"
if SYSTEM_PACKAGE="$CW_CARLIFE_PACKAGE" cw_install_apps; then echo "System app accepted" >&2; exit 1; fi
SYSTEM_PACKAGE="$CW_CARLIFE_PACKAGE" assert_status carlife_app_kind system
apk="$CW_SYSTEM/data/app/~~base=/$CW_CARWITH_PACKAGE/base.apk"
printf other > "$apk"
if cw_install_apps; then echo "Other version accepted as bundled" >&2; exit 1; fi
assert_status apk different
[ "$(cat "$apk")" = other ]
[ "$(wc -l < "$fixture/pm-installs")" = 3 ]
[ "$(wc -l < "$fixture/pm-grants")" = 4 ]
ok "system and different user installations are preserved"
cp "$CW_MODDIR/apps/CarWith.apk" "$apk"
carlife="$CW_SYSTEM/data/app/~~base=/$CW_CARLIFE_PACKAGE/base.apk"
printf other > "$carlife"
if cw_install_apps; then echo "Unrecognized CarLife version was accepted" >&2; exit 1; fi
[ "$(cat "$carlife")" = other ]
[ "$(wc -l < "$fixture/pm-installs")" = 3 ]
printf 'previous bundled CarLife fixture' > "$carlife"
previous=$(sha256sum "$carlife")
previous=${previous%% *}
if CW_CARLIFE_PREVIOUS_SHA="$previous" SYSTEM_PACKAGE="$CW_CARLIFE_PACKAGE" cw_install_apps; then
  echo "System CarLife was eligible for in-place upgrade" >&2
  exit 1
fi
cw_hash_matches "$carlife" "$previous"
[ "$(wc -l < "$fixture/pm-installs")" = 3 ]
CW_CARLIFE_PREVIOUS_SHA="$previous" cw_install_apps
assert_status carlife_apk match
assert_status apps_result OK
[ "$(wc -l < "$fixture/pm-installs")" = 4 ]
ok "only the previous bundled user copy of CarLife is upgraded in place"
cw_undeploy
assert_status reboot_required yes
assert_status binder found
FAKE_BOOT=boot-3
cw_guard
rm "$CW_SYSTEM/system_ext/framework/miui.car.server.jar"
FAKE_BINDER="not found"
cw_install_apps
assert_status reboot_required no
assert_status jar missing
assert_status binder missing
assert_status app_kind user
assert_status carlife_app_kind user
[ "$(wc -l < "$fixture/pm-installs")" = 4 ]
ok "undeploy stops the JAR on next boot and preserves both user apps"

FAKE_DEVICE=other expect_error DEVICE_MISMATCH cw_deploy
FAKE_REGION=mondrian_global expect_error REGION_MISMATCH cw_deploy
FAKE_SDK=36 expect_error SDK_MISMATCH cw_deploy
FAKE_ABI=x86_64 expect_error ABI_MISMATCH cw_deploy
FAKE_ROM=OS3.0.3.0.VMNEUXM expect_error ROM_MISMATCH cw_deploy
CORRUPT_CORE=framework.jar expect_error FRAMEWORK_MISMATCH cw_deploy
CORRUPT_CORE=services.jar expect_error SERVICES_MISMATCH cw_deploy
CORRUPT_CORE=miui-framework.jar expect_error MIUI_FRAMEWORK_MISMATCH cw_deploy
CORRUPT_CORE=miui-services.jar expect_error MIUI_SERVICES_MISMATCH cw_deploy
FAKE_UID=2000 expect_error ROOT_REQUIRED cw_deploy
touch "$CW_MODDIR/disable"
expect_error MODULE_DISABLED cw_deploy
rm "$CW_MODDIR/disable"
touch "$CW_MODDIR/remove"
expect_error MODULE_REMOVING cw_deploy
rm "$CW_MODDIR/remove"
mkdir -p "$CW_ADB/modules_update/$CW_ID"
expect_error UPDATE_PENDING cw_deploy
cw_undeploy
[ -f "$CW_ADB/modules_update/$CW_ID/skip_mount" ]
ok "undeploy also cancels staged update"
rm "$CW_ADB/modules_update/$CW_ID/skip_mount"
rmdir "$CW_ADB/modules_update/$CW_ID"
mv "$CW_ADB/post-fs-data.d/${CW_ID}_guard.sh" "$fixture/guard"
expect_error GUARD_MISSING cw_deploy
mv "$fixture/guard" "$CW_ADB/post-fs-data.d/${CW_ID}_guard.sh"

cp "$CW_MODDIR/apps/CarWith.apk" "$fixture/apk.backup"
printf 'corrupt' >> "$CW_MODDIR/apps/CarWith.apk"
expect_error APK_CORRUPT cw_deploy
cp "$fixture/apk.backup" "$CW_MODDIR/apps/CarWith.apk"
cp "$CW_MODDIR/system/system_ext/framework/miui.car.server.jar" "$fixture/jar.backup"
printf 'corrupt' >> "$CW_MODDIR/system/system_ext/framework/miui.car.server.jar"
expect_error JAR_CORRUPT cw_deploy
cp "$fixture/jar.backup" "$CW_MODDIR/system/system_ext/framework/miui.car.server.jar"
mv "$CW_MODDIR/apps/CarLife.apk" "$fixture/carlife.backup"
expect_error CARLIFE_CORRUPT cw_deploy
cp "$fixture/carlife.backup" "$CW_MODDIR/apps/CarLife.apk"
printf 'corrupt' >> "$CW_MODDIR/apps/CarLife.apk"
expect_error CARLIFE_CORRUPT cw_deploy
cp "$fixture/carlife.backup" "$CW_MODDIR/apps/CarLife.apk"
cw_deploy
FAKE_BOOT=boot-4 FAKE_ROM=OS3.0.3.0.VMNEUXM cw_guard
[ -f "$CW_MODDIR/skip_mount" ]
[ "$(cat "$CW_MODDIR/state/guard_reason")" = ROM_MISMATCH ]
ok "early OTA guard turns deployment off"
cw_deploy
FAKE_BOOT=boot-5 CORRUPT_CORE=services.jar cw_guard
[ -f "$CW_MODDIR/skip_mount" ]
[ "$(cat "$CW_MODDIR/state/guard_reason")" = SERVICES_MISMATCH ]
ok "early framework guard turns deployment off"
FAKE_ROM='bad"rom\with
newline' cw_status > "$fixture/escaped-status.json"
STATUS_FILE="$fixture/escaped-status.json" "$PYTHON_EXE" -c \
  'import json,os; s=json.load(open(os.environ["STATUS_FILE"])); assert "\"" in s["rom"] and "\\" in s["rom"]'
ok "JSON quotes, backslashes, and control characters"
mkdir -p "$CW_MODDIR/state"
printf 'APatch\n' > "$CW_MODDIR/state/manager"
[ "$(cw_backend)" = unconfirmed ]
mkdir -p "$CW_ADB/modules/fake_mount"
printf 'id=fake_mount\nmetamodule=1\n' > "$CW_ADB/modules/fake_mount/module.prop"
touch "$CW_ADB/modules/fake_mount/mount.sh"
[ "$(cw_backend)" = unconfirmed ]
expect_error MOUNT_BACKEND_MISSING cw_deploy
cw_write_state mount_mode invalid
expect_error MOUNT_BACKEND_MISSING cw_deploy
rm -f "$CW_MODDIR/skip_mount"
cw_guard
[ -f "$CW_MODDIR/skip_mount" ]
[ "$(cat "$CW_MODDIR/state/guard_reason")" = MOUNT_BACKEND_MISSING ]
ok "APatch requires native configuration even with a third-party backend present"

echo "RESULT $passed host fixture groups passed; no device validation."
