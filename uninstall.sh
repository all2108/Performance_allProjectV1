#!/system/bin/sh
# uninstall.sh
MODDIR=${0%/*}
pkill -f "$MODDIR/daemon.sh" 2>/dev/null
sh "$MODDIR/apply_tweaks.sh" restore_all_stock >/dev/null 2>&1
settings delete system min_refresh_rate 2>/dev/null
settings delete system peak_refresh_rate 2>/dev/null
rm -f /data/local/tmp/perf_allproject_snapshot.conf /data/local/tmp/perf_allproject_runtime.state