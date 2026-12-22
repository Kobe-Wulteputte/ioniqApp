#!/bin/sh
# ioniqapp-boot.sh - Boot-time bind-mount + localhost daemons launcher for IONIQ Control & Terminal.
# Safe & 100% reversible: never writes to the read-only rootfs; refuses stale QML after firmware updates.
set -u

PATH=/usr/sbin:/sbin:/usr/bin:/bin:$PATH
export PATH

BASE=/rw_data/ioniqapp
STAGE=/run/ioniqapp/qml
ALT_STAGE=/tmp/ioniqapp-qml
LOG=/tmp/ioniqapp-boot.log
PIDFILE=/run/ioniqappd.pid
TERMPID=/run/ioniqtermd.pid

DST_MENU=/app/share/AppHomeScreen/qml_eco3.0/component/QMenuPageNoDrag.qml
DST_HOME=/app/share/AppHomeScreen/qml_eco3.0/HomeScreen/QHMI_HomeScreenMain_Advanced.qml
DST_CPROF=/app/share/AppStandbyClock/qml_eco3.0/Screen_AppStandbyClock_Confirm_Profile.qml
DST_CSIMP=/app/share/AppStandbyClock/qml_eco3.0/Screen_AppStandbyClock_Confirm.qml
DST_SBAR=/app/share/Statusbar/qml_eco3.0/main.qml

SRC_MENU="$BASE/qml/QMenuPageNoDrag.qml"
SRC_HOME="$BASE/qml/QHMI_HomeScreenMain_Advanced.qml"
SRC_CPROF="$BASE/qml/Screen_AppStandbyClock_Confirm_Profile.qml"
SRC_CSIMP="$BASE/qml/Screen_AppStandbyClock_Confirm.qml"
SRC_SBAR="$BASE/qml/Statusbar_main.qml"
META="$BASE/qml/qml_stock.sha256"

log() {
    printf '[%s] %s\n' "$(date '+%H:%M:%S' 2>/dev/null || echo 00:00:00)" "$*" >> "$LOG" 2>/dev/null || true
}

is_mounted() {
    grep -qF " $1 " /proc/mounts 2>/dev/null
}

sha_of() {
    sha256sum "$1" 2>/dev/null | awk '{print $1}'
}

label_floor() {
    command -v chsmack >/dev/null 2>&1 || return 0
    for _p in "$@"; do
        [ -e "$_p" ] || continue
        if ! chsmack -a '_' "$_p" 2>/dev/null; then
            log "ERROR: chsmack -a '_' failed for $_p"
            return 1
        fi
    done
    return 0
}

# Stage QML onto tmpfs (/run/ioniqapp/qml, fallback /tmp/ioniqapp-qml) before bind-mounting.
# /rw_data lives on /dev/mapper/rw_data_enc whose systemd .device unit is inactive (dead),
# causing systemd to immediately auto-unmount runtime bind-mounts backed by /dev/mapper/rw_data_enc.
stage_qml_file() {
    src=$1; base_name=$2; dir=$3
    mkdir -p "$dir" 2>/dev/null || return 1
    chmod 755 "$(dirname "$dir")" "$dir" 2>/dev/null || true
    cp -f "$src" "$dir/$base_name" 2>> "$LOG" || return 1
    chmod 644 "$dir/$base_name" 2>/dev/null || true
    label_floor "$(dirname "$dir")" "$dir" "$dir/$base_name" || return 1
    return 0
}

safe_bind_qml() {
    src=$1; dst=$2; expected_sha=$3; name=$4
    [ -f "$src" ] && [ -f "$dst" ] || return 0
    if is_mounted "$dst"; then
        log "$name already bound"
        return 0
    fi
    if [ "${SKIP_SHA_CHECK:-0}" != "1" ]; then
        if [ -z "$expected_sha" ]; then
            log "REFUSED $name: missing expected stock sha in $META"
            return 1
        fi
        cur=$(sha_of "$dst")
        if [ "$cur" != "$expected_sha" ]; then
            log "REFUSED $name: stock sha $cur != expected $expected_sha"
            return 1
        fi
    fi
    if stage_qml_file "$src" "$name" "$STAGE"; then
        if mount --bind "$STAGE/$name" "$dst" 2>> "$LOG"; then
            mount -o remount,ro,bind "$dst" 2>/dev/null || true
            log "bound $name (via /run tmpfs, ro)"
        else
            log "ERROR $name: mount --bind from $STAGE failed"
            return 1
        fi
    elif stage_qml_file "$src" "$name" "$ALT_STAGE"; then
        if mount --bind "$ALT_STAGE/$name" "$dst" 2>> "$LOG"; then
            mount -o remount,ro,bind "$dst" 2>/dev/null || true
            log "bound $name (via /tmp tmpfs, ro)"
        else
            log "ERROR $name: mount --bind from $ALT_STAGE failed"
            return 1
        fi
    else
        log "ERROR $name: failed to stage onto tmpfs"
        return 1
    fi
}

do_bind_confirm() {
    STOCK_CONFIRM_PROFILE_SHA=""
    STOCK_CONFIRM_SHA=""
    [ -f "$META" ] && . "$META"
    label_floor "$BASE/qml" "$META" "$SRC_CPROF" "$SRC_CSIMP"
    safe_bind_qml "$SRC_CPROF" "$DST_CPROF" "$STOCK_CONFIRM_PROFILE_SHA" "Screen_AppStandbyClock_Confirm_Profile.qml"
    safe_bind_qml "$SRC_CSIMP" "$DST_CSIMP" "$STOCK_CONFIRM_SHA" "Screen_AppStandbyClock_Confirm.qml"
    return 0
}

do_unbind_confirm() {
    while is_mounted "$DST_CPROF"; do umount -l "$DST_CPROF" 2>/dev/null || break; done
    while is_mounted "$DST_CSIMP"; do umount -l "$DST_CSIMP" 2>/dev/null || break; done
    log "unbound Confirm QMLs (if mounted)"
    return 0
}

do_bind_statusbar() {
    STOCK_STATUSBAR_SHA=""
    [ -f "$META" ] && . "$META"
    label_floor "$BASE/qml" "$META" "$SRC_SBAR"
    safe_bind_qml "$SRC_SBAR" "$DST_SBAR" "$STOCK_STATUSBAR_SHA" "Statusbar_main.qml"
    return 0
}

do_unbind_statusbar() {
    while is_mounted "$DST_SBAR"; do umount -l "$DST_SBAR" 2>/dev/null || break; done
    log "unbound Statusbar QML (if mounted)"
    return 0
}

do_start() {
    if [ -f "$BASE/disabled" ]; then
        log "disabled marker present - skipping"
        return 0
    fi

    mkdir -p "$BASE/home" "$BASE/logs" "$BASE/logs/can" /run/ioniqapp 2>/dev/null || true
    rm -rf /tmp/ioniqapp-wifi.lock 2>/dev/null || true
    chmod 755 "$BASE" "$BASE/ui" "$BASE/qml" "$BASE/bin" "$BASE/home" "$BASE/logs" "$BASE/logs/can" /run/ioniqapp 2>/dev/null || true
    chmod 644 "$BASE/ui"/* "$BASE/qml"/* 2>/dev/null || true
    chmod 755 "$BASE/bin"/* 2>/dev/null || true
    label_floor "$BASE" "$BASE/ui" "$BASE/qml" "$BASE/bin" "$BASE/home" "$BASE/logs" "$BASE/logs/can" /run/ioniqapp \
        "$BASE/ui"/* "$BASE/qml"/* "$BASE/bin"/* || true

    STOCK_MENU_SHA=""
    STOCK_HOME_SHA=""
    STOCK_CONFIRM_PROFILE_SHA=""
    STOCK_CONFIRM_SHA=""
    STOCK_STATUSBAR_SHA=""
    [ -f "$META" ] && . "$META"

    # Auto-generate or refresh on-car patched QML if missing or after a compatible firmware OTA
    NEED_QML_PATCH=0
    if [ ! -f "$META" ] || [ ! -f "$SRC_MENU" ] || [ ! -f "$SRC_HOME" ]; then
        NEED_QML_PATCH=1
    elif ! is_mounted "$DST_MENU" && ! is_mounted "$DST_HOME"; then
        [ "$(sha_of "$DST_MENU")" != "$STOCK_MENU_SHA" ] && NEED_QML_PATCH=1
        [ "$(sha_of "$DST_HOME")" != "$STOCK_HOME_SHA" ] && NEED_QML_PATCH=1
    fi
    if [ "$NEED_QML_PATCH" = "1" ] && [ -x "$BASE/bin/ioniq-qmlpatch" ]; then
        while is_mounted "$DST_HOME"; do umount -l "$DST_HOME" 2>/dev/null || break; done
        while is_mounted "$DST_MENU"; do umount -l "$DST_MENU" 2>/dev/null || break; done
        do_unbind_confirm
        do_unbind_statusbar
        _stby_dir=""; [ -d /app/share/AppStandbyClock/qml_eco3.0 ] && _stby_dir=/app/share/AppStandbyClock/qml_eco3.0
        _sbar_dir=""; [ -d /app/share/Statusbar/qml_eco3.0 ] && _sbar_dir=/app/share/Statusbar/qml_eco3.0
        _ptmp=/tmp/ioniqapp-qmlpatch.$$
        if "$BASE/bin/ioniq-qmlpatch" /app/share/AppHomeScreen/qml_eco3.0 "$_ptmp" "$_stby_dir" "$_sbar_dir" >> "$LOG" 2>&1; then
            mkdir -p "$BASE/qml" 2>/dev/null || true
            cp -f "$_ptmp"/* "$BASE/qml/" 2>> "$LOG" || true
            chmod 644 "$BASE/qml"/* 2>/dev/null || true
            label_floor "$BASE/qml" "$BASE/qml"/* || true
            . "$META"
            log "on-car QML patch generated/refreshed cleanly"
        else
            log "WARN: on-car QML patch failed (incompatible firmware anchors) - keeping stock UI"
        fi
        rm -rf "$_ptmp" 2>/dev/null || true
    fi

    # Self-heal boot_attempts guard: if >= 2 consecutive boots failed to keep AppHomeScreen alive,
    # skip QML bind-mounts so the unit boots cleanly to stock UI (daemons still start for recovery).
    ATTEMPTS_FILE="$BASE/boot_attempts"
    attempts=$(cat "$ATTEMPTS_FILE" 2>/dev/null || echo 0)
    case "$attempts" in ''|*[!0-9]*) attempts=0 ;; esac
    if [ "$attempts" -ge 2 ]; then
        log "SELF-HEAL: boot_attempts=$attempts (>= 2) - skipping QML bind-mounts (stock UI preserved)"
    else
        printf '%s\n' "$((attempts + 1))" > "$ATTEMPTS_FILE" 2>/dev/null || true
        chmod 644 "$ATTEMPTS_FILE" 2>/dev/null || true
        label_floor "$ATTEMPTS_FILE" || true
        sync 2>/dev/null || true

        # Bind Home Grid QML
        safe_bind_qml "$SRC_MENU" "$DST_MENU" "$STOCK_MENU_SHA" "QMenuPageNoDrag.qml" || true
        safe_bind_qml "$SRC_HOME" "$DST_HOME" "$STOCK_HOME_SHA" "QHMI_HomeScreenMain_Advanced.qml" || true

        # Conditionally bind Auto-Confirm QML ONLY when enabled (/rw_data/ioniqapp/skip_confirm)
        if [ -f "$BASE/skip_confirm" ]; then
            do_bind_confirm
        else
            do_unbind_confirm
        fi

        # Conditionally bind Statusbar Quick-Action QML (enabled by default unless no_statusbar exists)
        if [ ! -f "$BASE/no_statusbar" ] && [ -f "$SRC_SBAR" ]; then
            do_bind_statusbar || true
        else
            do_unbind_statusbar
        fi

        # Apply saved Custom Boot Logo / Animation BEFORE ApplicationLauncher starts ApplicationManager
        [ -f "$BASE/mock" ] && export IONIQAPP_MOCK=1
        if [ -x "$BASE/bin/ioniq-bootlogo.sh" ]; then
            /bin/sh "$BASE/bin/ioniq-bootlogo.sh" boot_apply >> "$LOG" 2>&1 || true
        fi

        # Clear boot_attempts to 0 once AppHomeScreen stays alive for >35s
        if command -v setsid >/dev/null 2>&1; then
            setsid /bin/sh -c 'sleep 35; if pidof AppHomeScreen >/dev/null 2>&1; then printf "0\n" > "$1" 2>/dev/null && chsmack -a "_" "$1" 2>/dev/null || true; fi' _ "$ATTEMPTS_FILE" </dev/null >/dev/null 2>&1 &
        else
            ( sleep 35; if pidof AppHomeScreen >/dev/null 2>&1; then printf "0\n" > "$ATTEMPTS_FILE" 2>/dev/null && chsmack -a "_" "$ATTEMPTS_FILE" 2>/dev/null || true; fi ) </dev/null >/dev/null 2>&1 &
        fi
    fi
    # 1. Start ioniqappd (:8787)
    if [ ! -f "$PIDFILE" ] || ! kill -0 "$(cat "$PIDFILE" 2>/dev/null)" 2>/dev/null; then
        pkill -x ioniqappd 2>/dev/null || true
        MOCK_ARG=""
        [ -f "$BASE/mock" ] && MOCK_ARG="--mock"
        if command -v setsid >/dev/null 2>&1; then
            setsid "$BASE/bin/ioniqappd" -p 8787 -c "$BASE/bin/ioniqapp-ctl.sh" $MOCK_ARG </dev/null >> "$LOG" 2>&1 &
        else
            nohup "$BASE/bin/ioniqappd" -p 8787 -c "$BASE/bin/ioniqapp-ctl.sh" $MOCK_ARG </dev/null >> "$LOG" 2>&1 &
        fi
        echo $! > "$PIDFILE"
        log "started ioniqappd pid=$! mock=[$MOCK_ARG]"
    fi

    # 2. Start ioniqtermd (:8788)
    if [ -x "$BASE/bin/ioniqtermd" ]; then
        if [ ! -f "$TERMPID" ] || ! kill -0 "$(cat "$TERMPID" 2>/dev/null)" 2>/dev/null; then
            pkill -x ioniqtermd 2>/dev/null || true
            if command -v setsid >/dev/null 2>&1; then
                setsid "$BASE/bin/ioniqtermd" -p 8788 </dev/null >> "$LOG" 2>&1 &
            else
                nohup "$BASE/bin/ioniqtermd" -p 8788 </dev/null >> "$LOG" 2>&1 &
            fi
            echo $! > "$TERMPID"
            log "started ioniqtermd pid=$!"
        fi
    fi

    # 3. Start persistent Tier 1 background watchers if armed
    [ -f "$BASE/mock" ] && export IONIQAPP_MOCK=1
    [ -x "$BASE/bin/ioniq-ota.sh" ] && /bin/sh "$BASE/bin/ioniq-ota.sh" restart >/dev/null 2>&1 || true
    [ -x "$BASE/bin/ioniq-starkey.sh" ] && /bin/sh "$BASE/bin/ioniq-starkey.sh" restart >/dev/null 2>&1 || true
    [ -x "$BASE/bin/ioniq-rclimate.sh" ] && /bin/sh "$BASE/bin/ioniq-rclimate.sh" restart >/dev/null 2>&1 || true
    return 0
}

do_stop() {
    for pf in "$PIDFILE" "$TERMPID"; do
        if [ -f "$pf" ]; then
            kill "$(cat "$pf" 2>/dev/null)" 2>/dev/null || true
            rm -f "$pf" 2>/dev/null
        fi
    done
    pkill -x ioniqappd 2>/dev/null || true
    pkill -x ioniqtermd 2>/dev/null || true
    # Wait up to ~2s for daemons to exit so binary replacement never hits ETXTBSY
    _i=0
    while [ $_i -lt 20 ]; do
        if ! pidof ioniqappd ioniqtermd >/dev/null 2>&1; then
            break
        fi
        sleep 0.1 2>/dev/null || sleep 1
        _i=$((_i + 1))
    done
    pkill -9 -x ioniqappd 2>/dev/null || true
    pkill -9 -x ioniqtermd 2>/dev/null || true

    # Stop Tier 1/2 background watchers & active sessions cleanly
    for _pf in /run/ioniqapp/ota.pgid /run/ioniqapp/starkey.pgid /run/ioniqapp/rclimate.pgid /run/ioniqapp/precond.pid /run/ioniqapp/canlog.pid; do
        if [ -f "$_pf" ]; then
            _p=$(cat "$_pf" 2>/dev/null || echo "")
            [ -n "$_p" ] && { kill -TERM "-$_p" 2>/dev/null || kill "$_p" 2>/dev/null || true; }
            rm -f "$_pf" 2>/dev/null || true
        fi
    done

    while is_mounted "$DST_HOME"; do umount -l "$DST_HOME" 2>/dev/null || break; done
    while is_mounted "$DST_MENU"; do umount -l "$DST_MENU" 2>/dev/null || break; done
    while is_mounted /app/bin/hyundaiENew.mp4; do umount -l /app/bin/hyundaiENew.mp4 2>/dev/null || break; done
    do_unbind_confirm
    do_unbind_statusbar
    log "stopped ioniqapp"
    return 0
}

case "${1:-start}" in
    start)            do_start ;;
    stop)             do_stop ;;
    restart)          do_stop; sleep 1; do_start ;;
    bind-confirm)     do_bind_confirm ;;
    unbind-confirm)   do_unbind_confirm ;;
    bind-statusbar)   do_bind_statusbar ;;
    unbind-statusbar) do_unbind_statusbar ;;
    *)                echo "Usage: $0 {start|stop|restart|bind-confirm|unbind-confirm|bind-statusbar|unbind-statusbar}" >&2; exit 2 ;;
esac
