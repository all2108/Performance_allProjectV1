#!/system/bin/sh
# daemon.sh
MODDIR=${0%/*}
PERSIST_DIR="/data/adb/AllProject_Data/Performance_AllProject"
CONF_FILE="$PERSIST_DIR/config.conf"
PRESET_FILE="$PERSIST_DIR/game_presets.conf"
STATE_FILE="/data/local/tmp/perf_allproject_runtime.state"
ENGINE="$MODDIR/apply_tweaks.sh"

THERMAL_THROTTLED=0
LAST_FG=""
LAST_APPLIED=""
BYPASS_ACTIVE=0

set_refresh_rate() {
    HZ="$1"
    if [ "$HZ" = "0" ] || [ -z "$HZ" ]; then
        settings delete system min_refresh_rate 2>/dev/null
        settings delete system peak_refresh_rate 2>/dev/null
    else
        settings put system peak_refresh_rate "$HZ" 2>/dev/null
        settings put system min_refresh_rate "$HZ" 2>/dev/null
    fi
}

get_foreground_pkg() {
    dumpsys activity activities 2>/dev/null | grep -E "mResumedActivity|topResumedActivity" | head -n 1 | sed -E 's/.* ([a-zA-Z0-9._]+)\/.*/\1/'
}

while true; do
    . "$CONF_FILE" 2>/dev/null

    if [ "${AUTO_GAME_DAEMON:-0}" != "1" ]; then
        if [ "$BYPASS_ACTIVE" -eq 1 ]; then
            sh "$ENGINE" bypass_charging 0 >/dev/null 2>&1
            BYPASS_ACTIVE=0
        fi
        sleep 5
        continue
    fi

    TELE_RAW=$(sh "$ENGINE" telemetry)
    CUR_TEMP=$(echo "$TELE_RAW" | cut -d'|' -f6)
    BAT_PCT=$(echo "$TELE_RAW" | cut -d'|' -f11)
    TRIG="${THERMAL_TRIGGER_C:-46}"
    REC="${THERMAL_RECOVER_C:-42}"

    if [ "$THERMAL_THROTTLED" -eq 0 ] && [ "${CUR_TEMP:-0}" -ge "$TRIG" ]; then
        THERMAL_THROTTLED=1
        sh "$ENGINE" log_thermal "Thermal Guard aktif pada ${CUR_TEMP}C (>= ${TRIG}C)" >/dev/null 2>&1
    elif [ "$THERMAL_THROTTLED" -eq 1 ] && [ "${CUR_TEMP:-0}" -le "$REC" ]; then
        THERMAL_THROTTLED=0
    fi

    FG_PKG=$(get_foreground_pkg)
    [ -z "$FG_PKG" ] && FG_PKG="None"

    TARGET_PROF="${ACTIVE_PROFILE:-balanced}"
    TARGET_HZ="0"
    SRC_MODE="daemon_idle"
    IN_GAME=0

    PRESET_LINE=$(grep "^${FG_PKG}|" "$PRESET_FILE" 2>/dev/null | head -n 1)
    if [ -n "$PRESET_LINE" ]; then
        IN_GAME=1
    fi

    if [ "$THERMAL_THROTTLED" -eq 1 ]; then
        TARGET_PROF="balanced"
        TARGET_HZ="60"
        SRC_MODE="thermal_guard"
        T_STATE="Throttled (${CUR_TEMP}C >= ${TRIG}C)"
    else
        T_STATE="Normal (${CUR_TEMP}C)"
        if [ "$IN_GAME" -eq 1 ]; then
            P_PROF=$(echo "$PRESET_LINE" | cut -d'|' -f2)
            P_HZ=$(echo "$PRESET_LINE" | cut -d'|' -f3)
            [ "$P_PROF" != "default" ] && TARGET_PROF="$P_PROF"
            TARGET_HZ="$P_HZ"
            SRC_MODE="game_preset"
        fi
    fi

    # Smart Bypass Charging otomatis saat bermain game preset dengan baterai >= 80%
    if [ "${BYPASS_CHARGING:-0}" = "1" ] && [ "$IN_GAME" -eq 1 ] && [ "${BAT_PCT:-0}" -ge 80 ]; then
        if [ "$BYPASS_ACTIVE" -eq 0 ]; then
            sh "$ENGINE" bypass_charging 1 >/dev/null 2>&1
            BYPASS_ACTIVE=1
        fi
    else
        if [ "$BYPASS_ACTIVE" -eq 1 ]; then
            sh "$ENGINE" bypass_charging 0 >/dev/null 2>&1
            BYPASS_ACTIVE=0
        fi
    fi

    if [ "$TARGET_PROF" != "$LAST_APPLIED" ] || [ "$FG_PKG" != "$LAST_FG" ]; then
        sh "$ENGINE" set_profile_runtime "$TARGET_PROF" "$SRC_MODE" >/dev/null 2>&1
        set_refresh_rate "$TARGET_HZ"
        LAST_APPLIED="$TARGET_PROF"
        LAST_FG="$FG_PKG"
    fi

    cat << EOF > "$STATE_FILE"
APPLIED_PROFILE=${TARGET_PROF}
APPLIED_SOURCE=${SRC_MODE}
FG_APP=${FG_PKG}
THERMAL_STATE=${T_STATE}
EOF

    sleep 3
done