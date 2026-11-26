#!/system/bin/sh
# service.sh
MODDIR=${0%/*}
until [ "$(getprop sys.boot_completed)" = "1" ]; do
    sleep 2
done
until [ -d "/sdcard/Android" ]; do
    sleep 2
done

sh "$MODDIR/apply_tweaks.sh" boot_init >/dev/null 2>&1
pkill -f "$MODDIR/daemon.sh" 2>/dev/null
nohup sh "$MODDIR/daemon.sh" >/dev/null 2>&1 &