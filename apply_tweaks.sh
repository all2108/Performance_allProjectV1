#!/system/bin/sh
MODDIR=${0%/*}
PERSIST_DIR="/data/adb/AllProject_Data/Performance_AllProject"
CONF_FILE="$PERSIST_DIR/config.conf"
PRESET_FILE="$PERSIST_DIR/game_presets.conf"
SNAPSHOT_FILE="/data/local/tmp/perf_allproject_snapshot.conf"
STATE_FILE="/data/local/tmp/perf_allproject_runtime.state"
LOG_FILE="/data/local/tmp/perf_allproject.log"

mkdir -p "$PERSIST_DIR"
touch "$PRESET_FILE" "$LOG_FILE"

if [ ! -f "$CONF_FILE" ]; then
    cat << 'EOF' > "$CONF_FILE"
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

. "$CONF_FILE" 2>/dev/null

log_msg() {
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] [$1] [$2] $3" >> "$LOG_FILE"
}

is_uint() {
    case "$1" in
        ''|*[!0-9]*) return 1 ;;
        *) return 0 ;;
    esac
}

capture_stock_snapshot() {
    [ -f "$SNAPSHOT_FILE" ] && return 0

    {
        echo "# Stock Snapshot created at $(date)"
        for pol in /sys/devices/system/cpu/cpufreq/policy*; do
            [ -d "$pol" ] || continue
            PNAME=$(basename "$pol")
            GOV=$(cat "$pol/scaling_governor" 2>/dev/null)
            MINF=$(cat "$pol/scaling_min_freq" 2>/dev/null)
            MAXF=$(cat "$pol/scaling_max_freq" 2>/dev/null)
            [ -n "$GOV" ] && echo "SNAP_${PNAME}_GOV=${GOV}"
            [ -n "$MINF" ] && echo "SNAP_${PNAME}_MIN=${MINF}"
            [ -n "$MAXF" ] && echo "SNAP_${PNAME}_MAX=${MAXF}"
        done

        TCP=$(cat /proc/sys/net/ipv4/tcp_congestion_control 2>/dev/null)
        [ -n "$TCP" ] && echo "SNAP_TCP=${TCP}"

        SWAPPINESS=$(cat /proc/sys/vm/swappiness 2>/dev/null)
        DIRTY_RATIO=$(cat /proc/sys/vm/dirty_ratio 2>/dev/null)
        DIRTY_BG=$(cat /proc/sys/vm/dirty_background_ratio 2>/dev/null)
        VFS_CACHE=$(cat /proc/sys/vm/vfs_cache_pressure 2>/dev/null)
        [ -n "$SWAPPINESS" ] && echo "SNAP_VM_SWAPPINESS=${SWAPPINESS}"
        [ -n "$DIRTY_RATIO" ] && echo "SNAP_VM_DIRTY_RATIO=${DIRTY_RATIO}"
        [ -n "$DIRTY_BG" ] && echo "SNAP_VM_DIRTY_BG=${DIRTY_BG}"
        [ -n "$VFS_CACHE" ] && echo "SNAP_VM_VFS_CACHE=${VFS_CACHE}"

        for blk in /sys/block/mmcblk0 /sys/block/sda /sys/block/dm-0; do
            if [ -f "$blk/queue/read_ahead_kb" ]; then
                BNAME=$(basename "$blk" | tr '-' '_')
                RA=$(cat "$blk/queue/read_ahead_kb" 2>/dev/null)
                [ -n "$RA" ] && echo "SNAP_RA_${BNAME}=${RA}"
            fi
        done

        if [ -f /proc/ppm/enabled ]; then
            PPM_EN=$(awk '{print $NF}' /proc/ppm/enabled 2>/dev/null | tr -dc '0-9')
            [ -n "$PPM_EN" ] && echo "SNAP_PPM_ENABLED=${PPM_EN}"
        fi
    } > "$SNAPSHOT_FILE"

    log_msg "INFO" "SNAPSHOT" "Nilai bawaan perangkat berhasil disimpan."
}

restore_cpu_stock() {
    [ ! -f "$SNAPSHOT_FILE" ] && return 1
    . "$SNAPSHOT_FILE" 2>/dev/null
    for pol in /sys/devices/system/cpu/cpufreq/policy*; do
        [ -d "$pol" ] || continue
        PNAME=$(basename "$pol")
        eval "GOV=\$SNAP_${PNAME}_GOV"
        eval "MINF=\$SNAP_${PNAME}_MIN"
        eval "MAXF=\$SNAP_${PNAME}_MAX"
        [ -n "$GOV" ] && echo "$GOV" > "$pol/scaling_governor" 2>/dev/null
        [ -n "$MINF" ] && echo "$MINF" > "$pol/scaling_min_freq" 2>/dev/null
        [ -n "$MAXF" ] && echo "$MAXF" > "$pol/scaling_max_freq" 2>/dev/null
    done
    log_msg "OK" "RESTORE" "CPU governor & frekuensi dipulihkan ke bawaan."
}

restore_io_tcp_stock() {
    [ ! -f "$SNAPSHOT_FILE" ] && return 1
    . "$SNAPSHOT_FILE" 2>/dev/null
    [ -n "$SNAP_TCP" ] && echo "$SNAP_TCP" > /proc/sys/net/ipv4/tcp_congestion_control 2>/dev/null
    for blk in /sys/block/mmcblk0 /sys/block/sda /sys/block/dm-0; do
        if [ -f "$blk/queue/read_ahead_kb" ]; then
            BNAME=$(basename "$blk" | tr '-' '_')
            eval "RA=\$SNAP_RA_${BNAME}"
            [ -n "$RA" ] && echo "$RA" > "$blk/queue/read_ahead_kb" 2>/dev/null
        fi
    done
    log_msg "OK" "RESTORE" "I/O read-ahead & TCP dipulihkan ke bawaan."
}

restore_vm_stock() {
    [ ! -f "$SNAPSHOT_FILE" ] && return 1
    . "$SNAPSHOT_FILE" 2>/dev/null
    [ -n "$SNAP_VM_SWAPPINESS" ] && echo "$SNAP_VM_SWAPPINESS" > /proc/sys/vm/swappiness 2>/dev/null
    [ -n "$SNAP_VM_DIRTY_RATIO" ] && echo "$SNAP_VM_DIRTY_RATIO" > /proc/sys/vm/dirty_ratio 2>/dev/null
    [ -n "$SNAP_VM_DIRTY_BG" ] && echo "$SNAP_VM_DIRTY_BG" > /proc/sys/vm/dirty_background_ratio 2>/dev/null
    [ -n "$SNAP_VM_VFS_CACHE" ] && echo "$SNAP_VM_VFS_CACHE" > /proc/sys/vm/vfs_cache_pressure 2>/dev/null
    log_msg "OK" "RESTORE" "Parameter VM/RAM dipulihkan ke bawaan."
}

restore_ppm_stock() {
    [ ! -f /proc/ppm/policy_status ] && return 0
    for idx in 0 1 2 3 4 5 6 7 8 9; do
        echo "$idx 1" > /proc/ppm/policy_status 2>/dev/null
    done
    if [ -f "$SNAPSHOT_FILE" ]; then
        . "$SNAPSHOT_FILE" 2>/dev/null
        [ -n "$SNAP_PPM_ENABLED" ] && echo "$SNAP_PPM_ENABLED" > /proc/ppm/enabled 2>/dev/null
    fi
    log_msg "OK" "RESTORE" "Kebijakan daya & termal PPM dipulihkan."
}

set_bypass_charging() {
    EN="$1"
    CHG_OK=0
    if [ -w /sys/class/power_supply/battery/input_suspend ]; then
        echo "$EN" > /sys/class/power_supply/battery/input_suspend 2>/dev/null && CHG_OK=1
    elif [ -w /sys/class/power_supply/battery/charging_enabled ]; then
        VAL=1
        [ "$EN" = "1" ] && VAL=0
        echo "$VAL" > /sys/class/power_supply/battery/charging_enabled 2>/dev/null && CHG_OK=1
    elif [ -w /proc/mtk_battery_cmd/current_cmd ]; then
        if [ "$EN" = "1" ]; then
            echo "0 1" > /proc/mtk_battery_cmd/current_cmd 2>/dev/null && CHG_OK=1
        else
            echo "0 0" > /proc/mtk_battery_cmd/current_cmd 2>/dev/null && CHG_OK=1
        fi
    fi

    if [ "$CHG_OK" -eq 1 ]; then
        log_msg "OK" "CHARGING" "Bypass charging state=$EN."
    elif [ "$EN" = "1" ]; then
        log_msg "WARN" "CHARGING" "Node bypass charging tidak didukung kernel ini."
    fi
}

apply_cpu_profile() {
    PROF="$1"
    capture_stock_snapshot
    APPLIED=0

    for pol in /sys/devices/system/cpu/cpufreq/policy*; do
        [ -d "$pol" ] || continue
        AVAIL_GOV=$(cat "$pol/scaling_available_governors" 2>/dev/null)
        AVAIL_FREQ=$(cat "$pol/scaling_available_frequencies" 2>/dev/null)

        if [ "$PROF" = "performance" ]; then
            TARGET_GOV="schedutil"
            echo "$AVAIL_GOV" | grep -qw "performance" && TARGET_GOV="performance"
            echo "$TARGET_GOV" > "$pol/scaling_governor" 2>/dev/null && APPLIED=$((APPLIED + 1))

            if [ -n "$AVAIL_FREQ" ]; then
                MAX_F=$(echo "$AVAIL_FREQ" | tr ' ' '\n' | grep -E '^[0-9]+$' | sort -nr | head -n 1)
                MID_F=$(echo "$AVAIL_FREQ" | tr ' ' '\n' | grep -E '^[0-9]+$' | sort -n | awk '{a[NR]=$1} END{if(NR>0) print a[int(NR*0.6)+1]}')
                [ -n "$MAX_F" ] && echo "$MAX_F" > "$pol/scaling_max_freq" 2>/dev/null
                [ -n "$MID_F" ] && echo "$MID_F" > "$pol/scaling_min_freq" 2>/dev/null
            fi
        elif [ "$PROF" = "batterysaver" ]; then
            TARGET_GOV="schedutil"
            echo "$AVAIL_GOV" | grep -qw "powersave" && TARGET_GOV="powersave"
            echo "$TARGET_GOV" > "$pol/scaling_governor" 2>/dev/null && APPLIED=$((APPLIED + 1))

            if [ -n "$AVAIL_FREQ" ]; then
                MIN_F=$(echo "$AVAIL_FREQ" | tr ' ' '\n' | grep -E '^[0-9]+$' | sort -n | head -n 1)
                CAP_F=$(echo "$AVAIL_FREQ" | tr ' ' '\n' | grep -E '^[0-9]+$' | sort -n | awk '{a[NR]=$1} END{if(NR>0) print a[int(NR*0.65)+1]}')
                [ -n "$MIN_F" ] && echo "$MIN_F" > "$pol/scaling_min_freq" 2>/dev/null
                [ -n "$CAP_F" ] && echo "$CAP_F" > "$pol/scaling_max_freq" 2>/dev/null
            fi
        else
            restore_cpu_stock
            APPLIED=$((APPLIED + 1))
        fi
    done

    if [ "$APPLIED" -gt 0 ]; then
        log_msg "OK" "CPU" "Profil CPU '$PROF' diterapkan ($APPLIED policy)."
        return 0
    else
        log_msg "ERR" "CPU" "Node cpufreq tidak tersedia atau read-only."
        return 1
    fi
}

apply_io_tcp() {
    PROF="$1"
    capture_stock_snapshot
    if [ "${IO_TCP_TWEAK:-0}" != "1" ]; then
        restore_io_tcp_stock
        return 0
    fi

    RA_VAL=256
    [ "$PROF" = "performance" ] && RA_VAL=512
    [ "$PROF" = "batterysaver" ] && RA_VAL=128

    OK_CNT=0
    for blk in /sys/block/mmcblk0 /sys/block/sda /sys/block/dm-0; do
        if [ -w "$blk/queue/read_ahead_kb" ]; then
            echo "$RA_VAL" > "$blk/queue/read_ahead_kb" 2>/dev/null && OK_CNT=$((OK_CNT + 1))
        fi
    done

    AVAIL_TCP=$(cat /proc/sys/net/ipv4/tcp_available_congestion_control 2>/dev/null)
    if [ "$PROF" = "performance" ] && echo "$AVAIL_TCP" | grep -qw "bbr"; then
        echo "bbr" > /proc/sys/net/ipv4/tcp_congestion_control 2>/dev/null && OK_CNT=$((OK_CNT + 1))
    else
        echo "cubic" > /proc/sys/net/ipv4/tcp_congestion_control 2>/dev/null && OK_CNT=$((OK_CNT + 1))
    fi

    [ "$OK_CNT" -gt 0 ] && log_msg "OK" "IO_TCP" "I/O ($RA_VAL KB) & TCP diterapkan." || log_msg "ERR" "IO_TCP" "Gagal menulis node I/O atau TCP."
}

apply_vm() {
    PROF="$1"
    capture_stock_snapshot
    if [ "${VM_TWEAK:-0}" != "1" ]; then
        restore_vm_stock
        return 0
    fi

    SWAP_V=60
    [ "$PROF" = "performance" ] && SWAP_V=30
    [ "$PROF" = "batterysaver" ] && SWAP_V=80

    if echo "$SWAP_V" > /proc/sys/vm/swappiness 2>/dev/null; then
        log_msg "OK" "VM" "vm.swappiness diatur ke $SWAP_V."
    else
        log_msg "ERR" "VM" "Node /proc/sys/vm/swappiness tidak tersedia."
    fi
}

apply_touch() {
    PROF="$1"
    [ "${TOUCH_BOOST:-0}" != "1" ] && return 0
    VAL=0
    [ "$PROF" = "performance" ] && VAL=1

    TOUCH_OK=0
    for node in /sys/devices/platform/soc/*/*fts*/fts_game_mode /sys/class/touch/touch_dev/bump_sample_rate /proc/touchpanel/game_switch_enable; do
        if [ -w "$node" ]; then
            echo "$VAL" > "$node" 2>/dev/null && TOUCH_OK=1
        fi
    done

    if [ "$TOUCH_OK" -eq 1 ]; then
        log_msg "OK" "TOUCH" "Touch game mode diatur ke $VAL."
    else
        log_msg "WARN" "TOUCH" "Node touch boost hardware tidak ditemukan."
    fi
}

apply_ppm_safe() {
    PROF="$1"
    capture_stock_snapshot
    if [ "${PPM_EXPERIMENTAL:-0}" != "1" ] || [ "$PROF" != "performance" ]; then
        restore_ppm_stock
        return 0
    fi

    if [ ! -w /proc/ppm/policy_status ]; then
        log_msg "ERR" "PPM" "Node /proc/ppm/policy_status tidak didukung perangkat ini."
        return 1
    fi

    echo "1" > /proc/ppm/enabled 2>/dev/null
    log_msg "OK" "PPM" "PPM Experimental aktif (proteksi termal & PWR_THRO tetap dipertahankan)."
    return 0
}

apply_all_for_profile() {
    TARGET_PROF="$1"
    SRC="${2:-manual}"

    case "$TARGET_PROF" in
        balanced|performance|batterysaver) ;;
        *)
            log_msg "ERR" "VALIDATE" "Profil tidak valid ditolak: $TARGET_PROF"
            echo "ERR|Profil tidak valid"
            return 1
            ;;
    esac

    capture_stock_snapshot

    if [ "${CPU_TWEAK:-0}" = "1" ] || [ "$SRC" = "game_preset" ] || [ "$SRC" = "thermal_guard" ]; then
        apply_cpu_profile "$TARGET_PROF"
    else
        restore_cpu_stock
    fi

    apply_io_tcp "$TARGET_PROF"
    apply_vm "$TARGET_PROF"
    apply_touch "$TARGET_PROF"
    apply_ppm_safe "$TARGET_PROF"

    echo "APPLIED_PROFILE=${TARGET_PROF}" > "$STATE_FILE"
    echo "APPLIED_SOURCE=${SRC}" >> "$STATE_FILE"
    update_module_card
    echo "OK|Profil ${TARGET_PROF} diterapkan (${SRC})"
}

update_module_card() {
    PROP_FILE="$MODDIR/module.prop"
    [ ! -f "$PROP_FILE" ] && return
    . "$CONF_FILE" 2>/dev/null
    [ -f "$STATE_FILE" ] && . "$STATE_FILE" 2>/dev/null

    CUR_P="${APPLIED_PROFILE:-$ACTIVE_PROFILE}"
    NEW_DESC="description=🟢 Active: ${CUR_P} • Thermal ${THERMAL_TRIGGER_C}°C/${THERMAL_RECOVER_C}°C • Safe Stock-Snapshot Tuning."
    sed -i "s|^description=.*|${NEW_DESC}|g" "$PROP_FILE"
}

validate_and_save_config() {
    KEY="$1"
    VAL="$2"

    case "$KEY" in
        ACTIVE_PROFILE)
            case "$VAL" in
                balanced|performance|batterysaver) ;;
                *) echo "ERR|Profil ditolak oleh whitelist"; return 1 ;;
            esac
            ;;
        CPU_TWEAK|IO_TCP_TWEAK|VM_TWEAK|TOUCH_BOOST|PPM_EXPERIMENTAL|AUTO_GAME_DAEMON|BYPASS_CHARGING)
            case "$VAL" in
                0|1) ;;
                *) echo "ERR|Nilai toggle harus 0 atau 1"; return 1 ;;
            esac
            ;;
        THERMAL_TRIGGER_C|THERMAL_RECOVER_C)
            if ! is_uint "$VAL" || [ "$VAL" -lt 35 ] || [ "$VAL" -gt 60 ]; then
                echo "ERR|Suhu harus angka antara 35-60 C"
                return 1
            fi
            ;;
        *)
            log_msg "ERR" "SECURITY" "Kunci konfigurasi tidak dikenal ditolak: $KEY"
            echo "ERR|Kunci konfigurasi tidak diizinkan"
            return 1
            ;;
    esac

    if grep -q "^${KEY}=" "$CONF_FILE" 2>/dev/null; then
        sed -i "s|^${KEY}=.*|${KEY}=${VAL}|g" "$CONF_FILE"
    else
        echo "${KEY}=${VAL}" >> "$CONF_FILE"
    fi

    . "$CONF_FILE" 2>/dev/null
    log_msg "OK" "CONFIG" "Konfigurasi $KEY=$VAL disimpan."
    return 0
}

check_hardware_compat() {
    CPU_NODE="0"
    [ -d /sys/devices/system/cpu/cpufreq/policy0 ] && [ -w /sys/devices/system/cpu/cpufreq/policy0/scaling_governor ] && CPU_NODE="1"

    PPM_NODE="0"
    [ -w /proc/ppm/policy_status ] && PPM_NODE="1"

    GPU_NODE="0"
    if [ -d /proc/gpufreq ] || [ -d /proc/gpufreqv2 ] || [ -d /sys/class/kgsl/kgsl-3d0 ]; then
        GPU_NODE="1"
    fi

    TOUCH_NODE="0"
    for node in /sys/devices/platform/soc/*/*fts*/fts_game_mode /sys/class/touch/touch_dev/bump_sample_rate /proc/touchpanel/game_switch_enable; do
        [ -w "$node" ] && TOUCH_NODE="1" && break
    done

    TCP_NODE="0"
    [ -w /proc/sys/net/ipv4/tcp_congestion_control ] && TCP_NODE="1"

    VM_NODE="0"
    [ -w /proc/sys/vm/swappiness ] && VM_NODE="1"

    CHG_NODE="0"
    for node in /sys/class/power_supply/battery/input_suspend /sys/class/power_supply/battery/charging_enabled /proc/mtk_battery_cmd/current_cmd; do
        [ -w "$node" ] && CHG_NODE="1" && break
    done

    echo "${CPU_NODE}|${PPM_NODE}|${GPU_NODE}|${TOUCH_NODE}|${TCP_NODE}|${VM_NODE}|${CHG_NODE}"
}

get_temp_c() {
    BAT_RAW=$(cat /sys/class/power_supply/battery/temp 2>/dev/null)
    BAT_C=0
    [ -n "$BAT_RAW" ] && BAT_C=$((BAT_RAW / 10))

    MAX_TZ=0
    for tz in /sys/class/thermal/thermal_zone*/temp; do
        [ -r "$tz" ] || continue
        T_VAL=$(cat "$tz" 2>/dev/null | tr -dc '0-9')
        [ -z "$T_VAL" ] && continue
        [ "$T_VAL" -gt 1000 ] && T_VAL=$((T_VAL / 1000))
        if [ "$T_VAL" -gt "$MAX_TZ" ] && [ "$T_VAL" -lt 115 ]; then
            MAX_TZ="$T_VAL"
        fi
    done

    if [ "$MAX_TZ" -gt "$BAT_C" ]; then
        echo "$MAX_TZ"
    else
        echo "$BAT_C"
    fi
}

case "$1" in
    boot_init)
        capture_stock_snapshot
        . "$CONF_FILE" 2>/dev/null
        apply_all_for_profile "${ACTIVE_PROFILE:-balanced}" "boot"
        ;;
    set_profile)
        PROF="$2"
        if validate_and_save_config "ACTIVE_PROFILE" "$PROF"; then
            apply_all_for_profile "$PROF" "manual"
        fi
        ;;
    set_profile_runtime)
        apply_all_for_profile "$2" "$3"
        ;;
    set_toggle)
        KEY="$2"
        VAL="$3"
        if validate_and_save_config "$KEY" "$VAL"; then
            . "$CONF_FILE" 2>/dev/null
            apply_all_for_profile "${ACTIVE_PROFILE:-balanced}" "manual"
        fi
        ;;
    set_thermal)
        TRIG="$2"
        REC="$3"
        if ! is_uint "$TRIG" || ! is_uint "$REC" || [ "$REC" -ge "$TRIG" ]; then
            echo "ERR|Suhu pulih harus lebih rendah dari suhu pemicu"
            exit 1
        fi
        validate_and_save_config "THERMAL_TRIGGER_C" "$TRIG" >/dev/null && \
        validate_and_save_config "THERMAL_RECOVER_C" "$REC" >/dev/null && \
        echo "OK|Hysteresis disimpan: masuk ${TRIG}C, pulih ${REC}C"
        ;;
    bypass_charging)
        set_bypass_charging "$2"
        ;;
    deep_doze_once)
        dumpsys deviceidle force-idle 2>/dev/null
        log_msg "WARN" "DOZE" "Deep Doze (force-idle) dijalankan manual oleh pengguna."
        echo "OK|Deep Doze diaktifkan sementara"
        ;;
    set_game_preset)
        PKG=$(echo "$2" | tr -cd 'a-zA-Z0-9._')
        GPROF="$3"
        GHZ="$4"
        [ -z "$PKG" ] && echo "ERR|Nama paket tidak valid" && exit 1
        case "$GPROF" in
            balanced|performance|batterysaver|default) ;;
            *) echo "ERR|Profil game tidak valid"; exit 1 ;;
        esac
        case "$GHZ" in
            0|60|90|120|144) ;;
            *) echo "ERR|Refresh rate harus 0, 60, 90, 120, atau 144"; exit 1 ;;
        esac

        sed -i "/^${PKG}|/d" "$PRESET_FILE" 2>/dev/null
        if [ "$GPROF" != "default" ] || [ "$GHZ" != "0" ]; then
            echo "${PKG}|${GPROF}|${GHZ}" >> "$PRESET_FILE"
            log_msg "OK" "PRESET" "Preset game $PKG -> profil=$GPROF, hz=$GHZ"
            echo "OK|Preset ${PKG} disimpan"
        else
            log_msg "OK" "PRESET" "Preset game $PKG dihapus (kembali normal)."
            echo "OK|Preset ${PKG} dihapus"
        fi
        ;;
    restore_all_stock)
        restore_cpu_stock
        restore_io_tcp_stock
        restore_vm_stock
        restore_ppm_stock
        set_bypass_charging 0
        echo "APPLIED_PROFILE=stock" > "$STATE_FILE"
        echo "APPLIED_SOURCE=restore" >> "$STATE_FILE"
        echo "OK|Seluruh nilai kernel dipulihkan ke snapshot bawaan"
        ;;
    compat_check)
        check_hardware_compat
        ;;
    log_thermal)
        log_msg "WARN" "THERMAL" "$2"
        ;;
    telemetry)
        . "$CONF_FILE" 2>/dev/null
        APPLIED_PROFILE="${ACTIVE_PROFILE:-balanced}"
        APPLIED_SOURCE="manual"
        FG_APP="None"
        THERMAL_STATE="Normal"
        [ -f "$STATE_FILE" ] && . "$STATE_FILE" 2>/dev/null

        CUR_TEMP=$(get_temp_c)
        GOV0=$(cat /sys/devices/system/cpu/cpufreq/policy0/scaling_governor 2>/dev/null || echo "unknown")
        TCP_CUR=$(cat /proc/sys/net/ipv4/tcp_congestion_control 2>/dev/null || echo "unknown")
        BAT_PCT=$(cat /sys/class/power_supply/battery/capacity 2>/dev/null || echo "0")

        echo "${ACTIVE_PROFILE}|${APPLIED_PROFILE}|${APPLIED_SOURCE}|${FG_APP}|${THERMAL_STATE}|${CUR_TEMP}|${THERMAL_TRIGGER_C}|${THERMAL_RECOVER_C}|${GOV0}|${TCP_CUR}|${BAT_PCT}"
        ;;
    export_report)
        OUT_REPORT="/sdcard/Download/AllProject_Perf_Diagnostic_$(date +%Y%m%d_%H%M%S).txt"
        {
            echo "=== Performance_AllProject v6.0 Diagnostic Report ==="
            echo "Generated: $(date)"
            echo "Device Model: $(getprop ro.product.model)"
            echo "Android Version: $(getprop ro.build.version.release) (SDK $(getprop ro.build.version.sdk))"
            echo "Kernel: $(uname -r)"
            echo ""
            echo "--- Hardware Compatibility Flags (CPU|PPM|GPU|TOUCH|TCP|VM|CHG) ---"
            check_hardware_compat
            echo ""
            echo "--- Current Configuration ---"
            cat "$CONF_FILE" 2>/dev/null
            echo ""
            echo "--- Stock Snapshot ---"
            cat "$SNAPSHOT_FILE" 2>/dev/null
            echo ""
            echo "--- Recent Logs (Last 50 lines) ---"
            tail -n 50 "$LOG_FILE" 2>/dev/null
        } > "$OUT_REPORT"
        echo "OK|${OUT_REPORT}"
        ;;
esac