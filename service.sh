#!/system/bin/sh
CW_MODDIR=${0%/*}
. "$CW_MODDIR/lib.sh"
cw_apps_requested || exit 0
umask 077
cw_install_apps > "$CW_MODDIR/state/apps.log" 2>&1
