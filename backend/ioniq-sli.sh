#!/bin/sh
# ioniq-sli.sh - Event-driven EU UNECE Speed Limit Information (SLI / ISLA mute) on Ignition for Gen5W_L.
#
# Replaces continuous 15-second CAN polling loops with a zero-CPU D-Bus ignition signal watcher:
#   - Fires per ignition cycle (cold boot after AppHomeScreen/AppSetup finish startup with IGN ON,
#     plus every warm 0 -> 1 ign_status transition emitted by ApplicationManager on /tmp/session_appmgr).
#   - Primes AppSetup's USM support/state cache via read-only micom SetUSMInitialRequest so vrSetISLA
#     and mute_2s_press work even when Hyundai's Settings -> Vehicle screen was not opened yet.
#   - Never writes to '/' (stages busctl once in tmpfs /run/ioniqapp/AppHomeScreen) and never
#     overrides manual mid-drive speed-limit mode changes.
#
# Modes (persisted in /rw_data/ioniqapp/sli_mode):
#   off     -> disabled (100% stock EU UNECE behavior; watcher stopped)
#   oem     -> primes SetUSMInitialRequest + sends idempotent OEM session D-Bus vrSetISLA(int32:0)
#              (4-mode usmSpeedLimit -> Speed Limit Information) AND vrSetISLA(int32:3)
#              (260820+ usmDASpeedLimitWarningSound -> OFF) on /com/lge/avn/appmanager/info
#   mute2s  -> primes SetUSMInitialRequest + emits single-shot OEM mute_2s_press signal on /Information
#              (invokes AppSetup::onMuteLongPress() — exact 260820 2-second steering-wheel Mute handler)
#   can4ae  -> runs primed OEM vrSetISLA(0 + 3) + vehicle-matched 120 ms M-CAN SLI pulse via
#              micommanager SetCANMicomRecv:
#                - IONIQ 6 (CE_E*, 3DHigh USM):  0x00C2 [FF FF FF FF FF 04 FF FF] -> [00..00]
#                - IONIQ 5 / Inster (NE_E*/AX_E*, 3DLow/2D USM): 0x0013 [00 00 00 00 00 20 00 00] -> [00..00]
#                - Other UNECE Hyundai/Kia (ISLA2): 0x04AE [00 02 08 20 00 00 00 04] -> [00 02 08 20 00 00 00 00]
#
# Usage: ioniq-sli.sh {off|oem|mute2s|can4ae|can|state|watcher_state|last_event|trigger|watch|restart}
set -u

PATH=/usr/sbin:/sbin:/usr/bin:/bin:$PATH
export PATH

BASE=${IONIQAPP_BASE:-/rw_data/ioniqapp}
LOGDIR="$BASE/logs"
RUNDIR=/run/ioniqapp
mkdir -p "$LOGDIR" "$RUNDIR" 2>/dev/null || { LOGDIR=/tmp; RUNDIR=/tmp; }

LOG="$LOGDIR/sli.log"
FLAG="$BASE/sli_mode"
PGF="$RUNDIR/sli.pgid"
LASTF="$RUNDIR/sli.last"
BUSCTL_STAGE="$RUNDIR/AppHomeScreen"

log_sli() {
    if [ -f "$LOG" ]; then
        _sz=$(wc -c < "$LOG" 2>/dev/null | tr -d ' ' || echo 0)
        case "$_sz" in
            ''|*[!0-9]*) ;;
            *) [ "$_sz" -gt 131072 ] && tail -c 65536 "$LOG" > "$LOG.tmp" 2>/dev/null && mv -f "$LOG.tmp" "$LOG" 2>/dev/null || true ;;
        esac
    fi
    printf '[%s] %s\n' "$(date '+%Y-%m-%d %H:%M:%S' 2>/dev/null || echo 00:00:00)" "$*" >> "$LOG" 2>/dev/null || true
    command -v chsmack >/dev/null 2>&1 && chsmack -a '_' "$LOG" 2>/dev/null || true
}

set_last() {
    _stamp="$(date '+%H:%M:%S' 2>/dev/null || echo now) ($1)"
    printf '%s\n' "$_stamp" > "$LASTF.tmp" 2>/dev/null && mv -f "$LASTF.tmp" "$LASTF" 2>/dev/null || true
    chmod 644 "$LASTF" 2>/dev/null || true
    command -v chsmack >/dev/null 2>&1 && chsmack -a '_' "$LASTF" 2>/dev/null || true
}

is_running() {
    [ -f "$PGF" ] || return 1
    _p=$(cat "$PGF" 2>/dev/null || echo "")
    [ -n "$_p" ] && kill -0 "$_p" 2>/dev/null && grep -q 'ioniq-sli' "/proc/$_p/cmdline" 2>/dev/null
}

normalize_mode() {
    case "${1:-off}" in
        oem)        echo "oem" ;;
        mute2s)     echo "mute2s" ;;
        can|can4ae) echo "can4ae" ;;
        *)          echo "off" ;;
    esac
}

get_mode() {
    [ -f "$FLAG" ] || { echo "off"; return; }
    _m=$(tr -d '\r\n ' < "$FLAG" 2>/dev/null)
    normalize_mode "$_m"
}

load_session_bus() {
    DBUS_SESSION_BUS_ADDRESS=""
    if [ -f /tmp/session_appmgr.env ]; then
        . /tmp/session_appmgr.env 2>/dev/null || true
    fi
    if [ -z "${DBUS_SESSION_BUS_ADDRESS:-}" ] && [ -f /tmp/session_appmgr ]; then
        DBUS_SESSION_BUS_ADDRESS=$(head -n 1 /tmp/session_appmgr 2>/dev/null | tr -d '\r\n')
    fi
    if [ -z "${DBUS_SESSION_BUS_ADDRESS:-}" ]; then
        for _sp in $(pidof ApplicationManager AppSetup AppHomeScreen 2>/dev/null || true); do
            [ -r "/proc/$_sp/environ" ] || continue
            DBUS_SESSION_BUS_ADDRESS=$(tr '\0' '\n' < "/proc/$_sp/environ" 2>/dev/null | sed -n 's/^DBUS_SESSION_BUS_ADDRESS=//p' | head -n 1)
            [ -n "${DBUS_SESSION_BUS_ADDRESS:-}" ] && break
        done
    fi
    [ -n "${DBUS_SESSION_BUS_ADDRESS:-}" ] || return 1
    export DBUS_SESSION_BUS_ADDRESS
    return 0
}

query_ign_status() {
    if [ "${IONIQAPP_MOCK:-0}" = "1" ]; then
        echo 1
        return 0
    fi
    load_session_bus || { echo -1; return 1; }
    command -v dbus-send >/dev/null 2>&1 || { echo -1; return 1; }
    _out=$(dbus-send --session --print-reply --reply-timeout=2000 \
        --dest=com.lge.hyundai.avn.appmanager /Information \
        com.lge.avn.appmanager.info.ask_ign_status 2>/dev/null | awk '/int32/{print $2; exit}')
    case "$_out" in
        0|1) echo "$_out"; return 0 ;;
        *)   echo -1; return 1 ;;
    esac
}

ensure_busctl_stage() {
    [ -x "$BUSCTL_STAGE" ] && return 0
    [ -x /usr/bin/busctl ] || return 1
    mkdir -p "$RUNDIR" 2>/dev/null || return 1
    cp -f /usr/bin/busctl "$BUSCTL_STAGE.tmp" 2>/dev/null || return 1
    chmod 755 "$BUSCTL_STAGE.tmp" 2>/dev/null || true
    command -v chsmack >/dev/null 2>&1 && chsmack -a '_' "$RUNDIR" "$BUSCTL_STAGE.tmp" 2>/dev/null || true
    mv -f "$BUSCTL_STAGE.tmp" "$BUSCTL_STAGE" 2>/dev/null || return 1
    command -v chsmack >/dev/null 2>&1 && chsmack -a '_' "$BUSCTL_STAGE" 2>/dev/null || true
    return 0
}

pause_ms() {
    _ms=${1:-120}
    if command -v usleep >/dev/null 2>&1; then
        usleep "${_ms}000" 2>/dev/null && return 0
    fi
    case "$_ms" in
        120) sleep 0.12 2>/dev/null || sleep 1 ;;
        150) sleep 0.15 2>/dev/null || sleep 1 ;;
        450) sleep 0.45 2>/dev/null || sleep 1 ;;
        *)   sleep 1 ;;
    esac
}

detect_usm_can_family() {
    _ver=""
    for _vf in /app/share/version/* /etc/version.txt; do
        [ -f "$_vf" ] || continue
        _cand=$(head -n 1 "$_vf" 2>/dev/null | tr -d '\r\n ')
        case "$_cand" in
            CE_E.*|CE.*|NE_E.*|NE.*|AX_E.*|AX.*|OS_E.*|SX2*|CV_E.*|CV.*|SG2*|NQ5*|CN7*)
                _ver="$_cand"
                break
                ;;
            ?*)
                [ -z "$_ver" ] && _ver="$_cand"
                ;;
        esac
    done
    case "$_ver" in
        CE_E.*|CE.*)
            # IONIQ 6 uses 3DHigh USM (AppSetup 0x545cc0 -> CAN 0x00C2 d5=0x04 with 0xFF no-request fill)
            printf '00c2:%s' "$_ver"
            return 0
            ;;
        NE_E.*|NE.*|AX_E.*|AX.*|OS_E.*|SX2*)
            # IONIQ 5 / Inster / Kona use 3DLow/2D USM (AppSetup 0x539e80 -> CAN 0x0013 d5=0x20)
            printf '0013:%s' "$_ver"
            return 0
            ;;
    esac
    # On 260820 units where /etc/version.txt is generic (5W.XXX.S5W_L...), inspect VBTConfig.json and AP SSID
    _hint=""
    if [ -f /app/data/vbt/VBTConfig.json ]; then
        _hint=$(grep -i 'Default Device Name' /app/data/vbt/VBTConfig.json 2>/dev/null | head -n 1)
    fi
    for _cf in /run/iap2bt/iap2bt.conf /rw_data/om/b/iap2bt.conf; do
        if [ -f "$_cf" ]; then
            _hint="$_hint $(grep -i '^ssid=' "$_cf" 2>/dev/null | head -n 1)"
        fi
    done
    _hup=$(printf '%s' "$_hint" | tr 'a-z' 'A-Z')
    case "$_hup" in
        *"IONIQ 6"*|*"IONIQ6"*|*"IONIQ-6"*)
            printf '00c2:%s' "${_ver:-IONI6}"
            return 0
            ;;
        *"IONIQ 5"*|*"IONIQ5"*|*"IONIQ-5"*|*"INSTER"*|*"CASPER"*|*"KONA"*)
            printf '0013:%s' "${_ver:-IONI5}"
            return 0
            ;;
    esac
    # Kia / ISLA2 fallback (M-CAN 0x04AE)
    printf '04ae:%s' "${_ver:-unknown}"
}

prime_usm_initial_request() {
    if ensure_busctl_stage; then
        "$BUSCTL_STAGE" call com.lge.car.micom /Can com.lge.car.micom.can SetUSMInitialRequest >/dev/null 2>&1
        _prc=$?
        pause_ms 450
        return "$_prc"
    fi
    return 127
}

apply_sli() {
    _reason=${1:-manual}
    _mode=$(normalize_mode "${2:-$(get_mode)}")
    [ "$_mode" = "off" ] && _mode="can4ae"

    if [ "${IONIQAPP_MOCK:-0}" = "1" ]; then
        log_sli "MOCK apply SLI mode=$_mode reason=$_reason -> ok"
        set_last "$_reason"
        echo "ok:$_mode"
        return 0
    fi

    # Prime AppSetup's m_usmSupportMap, usmSpeedLimit (0x2e0), and usmDASpeedLimitWarningSound (0x202)
    # so AppSetup knows the vehicle's live USM configuration even before Settings -> Vehicle is opened.
    prime_usm_initial_request
    _prime_rc=$?

    _vr0_rc="-"
    _vr3_rc="-"
    _mute_rc="-"
    if load_session_bus && command -v dbus-send >/dev/null 2>&1; then
        if [ "$_mode" = "mute2s" ]; then
            # Exact 260820 steering-wheel 2-second Mute shortcut (AppSetup::onMuteLongPress).
            dbus-send --session --type=signal /Information \
                com.lge.avn.appmanager.info.mute_2s_press >/dev/null 2>&1
            _mute_rc=$?
        else
            # Idempotent OEM vrSetISLA signals (canonical AppVH path /com/lge/avn/appmanager/info):
            #   int32:0 -> setUsmSpeedLimit(2) [Speed Limit Information on 4-mode ISLA_OptUsmSta]
            #   int32:3 -> setUsmDASpeedLimitWarningSound(false) [Warning Sound OFF on 260820/ISLA2]
            dbus-send --session --type=signal /com/lge/avn/appmanager/info \
                com.lge.avn.appmanager.info.vrSetISLA int32:0 >/dev/null 2>&1
            _vr0_rc=$?
            pause_ms 150
            dbus-send --session --type=signal /com/lge/avn/appmanager/info \
                com.lge.avn.appmanager.info.vrSetISLA int32:3 >/dev/null 2>&1
            _vr3_rc=$?
        fi
    fi

    _can_rc="-"
    _can_tag="-"
    if [ "$_mode" = "can4ae" ]; then
        _fam_ver=$(detect_usm_can_family)
        _fam=${_fam_ver%%:*}
        _can_tag="$_fam"
        if ensure_busctl_stage; then
            case "$_fam" in
                00c2)
                    "$BUSCTL_STAGE" call com.lge.car.micom /Can com.lge.car.micom.can SetCANMicomRecv \
                        ay 11 0 194 8 255 255 255 255 255 4 255 255 >/dev/null 2>&1
                    _rc1=$?
                    pause_ms 120
                    "$BUSCTL_STAGE" call com.lge.car.micom /Can com.lge.car.micom.can SetCANMicomRecv \
                        ay 11 0 194 8 0 0 0 0 0 0 0 0 >/dev/null 2>&1
                    _rc2=$?
                    ;;
                0013)
                    "$BUSCTL_STAGE" call com.lge.car.micom /Can com.lge.car.micom.can SetCANMicomRecv \
                        ay 11 0 19 8 0 0 0 0 0 32 0 0 >/dev/null 2>&1
                    _rc1=$?
                    pause_ms 120
                    "$BUSCTL_STAGE" call com.lge.car.micom /Can com.lge.car.micom.can SetCANMicomRecv \
                        ay 11 0 19 8 0 0 0 0 0 0 0 0 >/dev/null 2>&1
                    _rc2=$?
                    ;;
                *)
                    "$BUSCTL_STAGE" call com.lge.car.micom /Can com.lge.car.micom.can SetCANMicomRecv \
                        ay 11 4 174 8 0 2 8 32 0 0 0 4 >/dev/null 2>&1
                    _rc1=$?
                    pause_ms 120
                    "$BUSCTL_STAGE" call com.lge.car.micom /Can com.lge.car.micom.can SetCANMicomRecv \
                        ay 11 4 174 8 0 2 8 32 0 0 0 0 >/dev/null 2>&1
                    _rc2=$?
                    ;;
            esac
            _can_rc="${_rc1}/${_rc2}"
        else
            _can_rc="no_busctl"
        fi
    fi

    log_sli "applied SLI mode=$_mode reason=$_reason prime=$_prime_rc vr0=$_vr0_rc vr3=$_vr3_rc mute2s=$_mute_rc can($_can_tag)=$_can_rc"
    set_last "$_reason"
    echo "ok:$_mode"
    return 0
}

start_watcher() {
    is_running && return 0
    if command -v setsid >/dev/null 2>&1; then
        setsid /bin/sh "$0" watch </dev/null >/dev/null 2>&1 &
    else
        nohup /bin/sh "$0" watch </dev/null >/dev/null 2>&1 &
    fi
}

stop_watcher() {
    if [ -f "$PGF" ]; then
        _p=$(cat "$PGF" 2>/dev/null || echo "")
        [ -n "$_p" ] && is_running && { kill -TERM "-$_p" 2>/dev/null || kill "$_p" 2>/dev/null || true; }
        rm -f "$PGF" 2>/dev/null || true
    fi
}

case "${1:-state}" in
    oem|mute2s|can4ae|can)
        _nm=$(normalize_mode "$1")
        mkdir -p "$BASE" 2>/dev/null || true
        printf '%s\n' "$_nm" > "$FLAG"
        chmod 644 "$FLAG" 2>/dev/null || true
        command -v chsmack >/dev/null 2>&1 && chsmack -a '_' "$FLAG" 2>/dev/null || true
        sync 2>/dev/null || true
        start_watcher
        log_sli "mode set to: $_nm"
        # Apply immediately when changed manually with ignition ON (except toggle-based mute2s uses Test button explicitly
        # or applies once if user just selected mute2s while driving/ready).
        if [ "$(query_ign_status)" = "1" ] && [ "$_nm" != "mute2s" ]; then
            apply_sli "enable" "$_nm" >/dev/null 2>&1 || true
        fi
        echo "$_nm"
        ;;
    off)
        rm -f "$FLAG" 2>/dev/null || true
        stop_watcher
        rm -f "$BUSCTL_STAGE" 2>/dev/null || true
        sync 2>/dev/null || true
        log_sli "mode set to: off (watcher stopped)"
        echo "off"
        ;;
    state)
        get_mode
        ;;
    watcher_state)
        is_running && echo "running" || echo "stopped"
        ;;
    last_event)
        if [ -f "$LASTF" ]; then
            head -n 1 "$LASTF" 2>/dev/null | tr -d '\r\n'
        else
            printf 'none'
        fi
        echo ""
        ;;
    trigger)
        _tm=$(normalize_mode "${2:-$(get_mode)}")
        [ "$_tm" = "off" ] && _tm="can4ae"
        apply_sli "manual_test" "$_tm"
        ;;
    restart)
        stop_watcher
        [ "$(get_mode)" != "off" ] && start_watcher
        ;;
    watch)
        is_running && exit 0
        echo $$ > "$PGF"
        command -v chsmack >/dev/null 2>&1 && chsmack -a '_' "$PGF" 2>/dev/null || true
        trap 'rm -f "$PGF"; kill 0 2>/dev/null || true; exit 0' TERM INT
        log_sli "==== SLI ignition watcher started (mode=$(get_mode), can_family=$(detect_usm_can_family)) ===="

        if [ "${IONIQAPP_MOCK:-0}" = "1" ]; then
            apply_sli "mock_boot" "$(get_mode)" >/dev/null 2>&1 || true
            while [ "$(get_mode)" != "off" ]; do sleep 10; done
            rm -f "$PGF" 2>/dev/null || true
            exit 0
        fi

        # Wait up to ~75s on cold boot for session D-Bus + ApplicationManager + AppSetup + AppHomeScreen
        # so we do not fire while AppLauncher is still mid-preload before AppSetup has registered its slots.
        _w=0
        while [ "$_w" -lt 75 ]; do
            if load_session_bus && pidof ApplicationManager >/dev/null 2>&1 && pidof AppSetup >/dev/null 2>&1 && pidof AppHomeScreen >/dev/null 2>&1; then
                break
            fi
            sleep 1
            _w=$((_w + 1))
        done

        _last_ign=$(query_ign_status)
        if [ "$_last_ign" = "1" ] && [ "$(get_mode)" != "off" ]; then
            # Cold boot with ignition already ON: give AppSetup D-Bus slots & ADAS camera 7s to settle.
            # For idempotent modes (oem / can4ae), follow up once at +14s; for toggle-based mute2s, fire strictly ONCE.
            (
                sleep 7
                _cm=$(get_mode)
                if [ "$_cm" != "off" ] && [ "$(query_ign_status)" = "1" ]; then
                    apply_sli "boot_ign_on" "$_cm" >/dev/null 2>&1 || true
                fi
                sleep 14
                _cm2=$(get_mode)
                if [ "$_cm2" = "oem" ] || [ "$_cm2" = "can4ae" ]; then
                    if [ "$(query_ign_status)" = "1" ]; then
                        apply_sli "boot_confirm" "$_cm2" >/dev/null 2>&1 || true
                    fi
                fi
            ) </dev/null >/dev/null 2>&1 &
        fi

        if ! command -v dbus-monitor >/dev/null 2>&1; then
            log_sli "WARN: dbus-monitor unavailable - falling back to lightweight 5s ign_status edge check"
            while [ "$(get_mode)" != "off" ]; do
                _cur=$(query_ign_status)
                if [ "$_cur" = "1" ] && [ "$_last_ign" != "1" ]; then
                    _last_ign=1
                    (
                        sleep 6
                        _cm=$(get_mode)
                        [ "$_cm" != "off" ] && [ "$(query_ign_status)" = "1" ] && apply_sli "ign_on" "$_cm" >/dev/null 2>&1 || true
                    ) </dev/null >/dev/null 2>&1 &
                elif [ "$_cur" = "0" ]; then
                    _last_ign=0
                fi
                sleep 5
            done
            rm -f "$PGF" 2>/dev/null || true
            exit 0
        fi

        while [ "$(get_mode)" != "off" ]; do
            if ! load_session_bus; then
                sleep 3
                continue
            fi
            _stf="$RUNDIR/sli.ign.$$"
            printf '%s\n' "${_last_ign:-0}" > "$_stf" 2>/dev/null || true
            dbus-monitor --session "type='signal',interface='com.lge.avn.appmanager.info',member='ign_status'" 2>>"$LOG" |
            while read -r _t1 _t2 _rest; do
                case "$_t1" in
                    signal)
                        case "$_t2 $_rest" in
                            *member=ign_status*) _expect=1 ;;
                            *) _expect=0 ;;
                        esac
                        ;;
                    int32)
                        [ "${_expect:-0}" = "1" ] || continue
                        _expect=0
                        _prev=$(cat "$_stf" 2>/dev/null || echo 0)
                        if [ "$_t2" = "1" ] && [ "$_prev" != "1" ]; then
                            printf '1\n' > "$_stf" 2>/dev/null || true
                            log_sli "ign_status transition 0 -> 1 detected; scheduling SLI in 6s"
                            (
                                sleep 6
                                _cm=$(get_mode)
                                if [ "$_cm" != "off" ] && [ "$(query_ign_status)" = "1" ]; then
                                    apply_sli "ign_on" "$_cm" >/dev/null 2>&1 || true
                                fi
                            ) </dev/null >/dev/null 2>&1 &
                        elif [ "$_t2" = "0" ]; then
                            printf '0\n' > "$_stf" 2>/dev/null || true
                            log_sli "ign_status -> 0 (armed for next ignition ON)"
                        fi
                        ;;
                esac
            done
            _last_ign=$(cat "$_stf" 2>/dev/null || echo 0)
            rm -f "$_stf" 2>/dev/null || true
            [ "$(get_mode)" != "off" ] && sleep 3
        done

        rm -f "$PGF" 2>/dev/null || true
        log_sli "watcher ended"
        ;;
    *)
        echo "Usage: $0 {off|oem|mute2s|can4ae|can|state|watcher_state|last_event|trigger|watch|restart}" >&2
        exit 2
        ;;
esac
