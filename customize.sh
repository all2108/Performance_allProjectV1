#!/system/bin/sh
ui_print "=========================================="
ui_print "  Menginstal Performance_AllProject v6.0  "
ui_print "  Developer: AllProject                   "
ui_print "=========================================="

for shfile in "$MODPATH"/*.sh; do
    [ -f "$shfile" ] && sed -i 's/\r$//' "$shfile" 2>/dev/null
done

PERSIST_DIR="/data/adb/AllProject_Data/Performance_AllProject"
mkdir -p "$PERSIST_DIR"

if [ ! -f "$PERSIST_DIR/config.conf" ]; then
    cat << 'EOF' > "$PERSIST_DIR/config.conf"
ACTIVE_PROFILE=balanced
CPU_TWEAK=0
IO_TCP_TWEAK=0
VM_TWEAK=0
TOUCH_BOOST=0
PPM_EXPERIMENTAL=0
AUTO_GAME_DAEMON=0
BYPASS_CHARGING=0
THERMAL_TRIGGER_C=46
THERMAL_RECOVER_C=42
EOF
fi

touch "$PERSIST_DIR/game_presets.conf"
chmod -R 0755 "$PERSIST_DIR"

set_perm_recursive "$MODPATH" 0 0 0755 0644
set_perm "$MODPATH/apply_tweaks.sh" 0 0 0755
set_perm "$MODPATH/daemon.sh" 0 0 0755
set_perm "$MODPATH/service.sh" 0 0 0755
set_perm "$MODPATH/uninstall.sh" 0 0 0755

ui_print "=========================================="
ui_print " Instalasi v6.0 Selesai!                  "
ui_print " Konfigurasi tersimpan permanen.          "
ui_print "=========================================="