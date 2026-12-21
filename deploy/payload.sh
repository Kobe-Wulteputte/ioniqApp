#!/bin/sh
# payload.sh - Offline USB installer / live updater / uninstaller for IONIQ Control (SINON compatible).
# Coexists cleanly with ioniq6-carplay: if no ioniqapp marker is present, hands over to payload.carplay.sh.
#
# Markers at USB stick root (renamed to <marker>.done after running):
#   deploy-ioniqapp         install/update /rw_data/ioniqapp + service, start & reload Home live (NO reboot!)
#   deploy-ioniqapp-reboot  same as above, then cleanly reboot the head unit
#   uninstall-ioniqapp      stop service, remove unit & /rw_data/ioniqapp, reload Home live (NO reboot!)
set -u

usb_root=${1:-}
if [ -z "$usb_root" ] || [ ! -d "$usb_root" ]; then
    case "$0" in */*) usb_root=${0%/*} ;; *) usb_root=. ;; esac
fi
if [ ! -f "$usb_root/payload.sh" ]; then
    for d in /media/usb/*/* /media/usb/* /mnt/*; do
        [ -f "$d/payload.sh" ] && { usb_root=$d; break; }
    done
fi

# Stage static busybox if available on stick
if [ -f "$usb_root/sinon-busybox" ]; then BB="$usb_root/sinon-busybox"
elif [ -f "$usb_root/busybox" ]; then BB="$usb_root/busybox"
else BB=/bin/busybox; fi
if [ -f "$BB" ]; then
    cp "$BB" /tmp/.iqbb 2>/dev/null && chmod 755 /tmp/.iqbb && BB=/tmp/.iqbb
fi

LOG="$usb_root/IONIQAPP-INSTALL.log"
log() {
    printf '[%s] %s\n' "$(date '+%Y-%m-%d %H:%M:%S' 2>/dev/null || echo 0)" "$*" >> "$LOG"
    "$BB" sync 2>/dev/null || sync 2>/dev/null || true
}
reboot_hu() {
    "$BB" sync 2>/dev/null || sync 2>/dev/null || true
    /sbin/reboot 2>/dev/null || systemctl reboot 2>/dev/null || reboot
}

# ---- DIAGNOSTICS + LAN/SSH RECOVERY (read-only on /rw_data/ioniqapp) ---------
if [ -f "$usb_root/diag-ioniqapp" ]; then
    DLOG="$usb_root/IONIQAPP-DIAG.log"
    {
        echo "=== IONIQAPP DIAG $(date 2>/dev/null || echo 0) ==="
        uname -a; uptime
        echo "=== /tmp/ioniqapp-boot.log ==="
        cat /tmp/ioniqapp-boot.log 2>&1 || true
        echo "=== /tmp/ioniqapp.log ==="
        cat /tmp/ioniqapp.log 2>&1 || true
        echo "=== systemctl status ioniqapp.service ==="
        systemctl status ioniqapp.service --no-pager 2>&1 || true
        echo "=== /proc/mounts (AppHome/AppStandby/rw_data/run) ==="
        grep -E 'AppHomeScreen|AppStandbyClock|ioniqapp|/rw_data|/run' /proc/mounts 2>&1 || true
        echo "=== ls /rw_data/ioniqapp & /run/ioniqapp ==="
        ls -la /rw_data/ioniqapp /rw_data/ioniqapp/bin /rw_data/ioniqapp/qml /run/ioniqapp /run/ioniqapp/qml 2>&1 || true
        echo "=== qml_stock.sha256 & live Confirm sha ==="
        cat /rw_data/ioniqapp/qml/qml_stock.sha256 2>&1 || true
        sha256sum /app/share/AppStandbyClock/qml_eco3.0/Screen_AppStandbyClock_Confirm_Profile.qml /app/share/AppStandbyClock/qml_eco3.0/Screen_AppStandbyClock_Confirm.qml 2>&1 || true
        echo "=== ps ==="
        ps -ef 2>/dev/null | grep -E 'ioniq|AppStandby|AppHome|AppLauncher|wpa|dropbear|iap2' | grep -v grep || true
        echo "=== /proc/net/tcp (8787=2253, 8788=2254, 2222=08AE) ==="
        grep -E ':(2253|2254|08AE) ' /proc/net/tcp 2>&1 || true
        echo "=== wlan0 ==="
        ip addr show wlan0 2>&1 || true
        iw dev wlan0 info 2>&1 || true
        echo "=== SMACK denials (recent) ==="
        grep -E 'standby|ioniq|Confirm|home|dropbear' /log_data/audit/audit.log 2>/dev/null | tail -30 || true
        echo "=== DLT (latest 4 files) ==="
        for f in $(ls -t /log_data/dltlog/*.dlt 2>/dev/null | head -4); do
            echo "--- $f ---"
            strings "$f" 2>/dev/null | grep -E 'IONIQAPP|auto-confirm|Confirm_Profile|NotifyConfirmStatus|confirmSkPressed|is_standby_agree_pressed|ignoreActionConfirm|AppStandbyClockEngine' | tail -40 || true
        done
    } > "$DLOG" 2>&1
    mv "$usb_root/diag-ioniqapp" "$usb_root/diag-ioniqapp.done" 2>/dev/null || true
    "$BB" sync 2>/dev/null || sync 2>/dev/null || true
    # Bring up home Wi-Fi + Dropbear SSH (:2222) so live SSH debugging works immediately
    if [ -f "$usb_root/lan.sh" ]; then
        /bin/sh "$usb_root/lan.sh" "$usb_root" >> "$DLOG" 2>&1 || true
    fi
    "$BB" sync 2>/dev/null || sync 2>/dev/null || true
    exit 0
fi

# ---- UNINSTALL (live, instant rollback) --------------------------------------
if [ -f "$usb_root/uninstall-ioniqapp" ]; then
    log "=== uninstall-ioniqapp start usb_root=$usb_root ==="
    [ -x /rw_data/ioniqapp/bin/ioniqapp-boot.sh ] && /bin/sh /rw_data/ioniqapp/bin/ioniqapp-boot.sh stop 2>/dev/null || true
    pkill -x ioniqappd 2>/dev/null || true
    pkill -x ioniqtermd 2>/dev/null || true
    for _m in \
        /app/share/AppHomeScreen/qml_eco3.0/HomeScreen/QHMI_HomeScreenMain_Advanced.qml \
        /app/share/AppHomeScreen/qml_eco3.0/component/QMenuPageNoDrag.qml \
        /app/share/AppStandbyClock/qml_eco3.0/Screen_AppStandbyClock_Confirm_Profile.qml \
        /app/share/AppStandbyClock/qml_eco3.0/Screen_AppStandbyClock_Confirm.qml \
        /app/share/Statusbar/qml_eco3.0/main.qml \
        /app/bin/hyundaiENew.mp4; do
        while grep -qF " $_m " /proc/mounts 2>/dev/null; do umount -l "$_m" 2>/dev/null || break; done
    done
    rm -rf /run/ioniqapp /tmp/ioniqapp-qml /tmp/ioniqapp-boot.mp4 2>/dev/null || true
    if [ -f /etc/systemd/system/ioniqapp.service ] || [ -L /etc/systemd/system/multi-user.target.wants/ioniqapp.service ]; then
        mount -o remount,rw / 2>/dev/null || true
        rm -f /etc/systemd/system/multi-user.target.wants/ioniqapp.service /etc/systemd/system/ioniqapp.service
        systemctl daemon-reload 2>/dev/null || true
        "$BB" sync 2>/dev/null || sync 2>/dev/null || true
        mount -o remount,ro / 2>/dev/null || true
    fi
    rm -rf /rw_data/ioniqapp
    pkill -x AppHomeScreen 2>/dev/null || true
    mv "$usb_root/uninstall-ioniqapp" "$usb_root/uninstall-ioniqapp.done" 2>/dev/null || true
    log "uninstalled cleanly (AppHomeScreen reloaded, no reboot needed)"
    if [ -f "$usb_root/payload.carplay.sh" ]; then
        exec /bin/sh "$usb_root/payload.carplay.sh" "$usb_root"
    fi
    exit 0
fi

# ---- INSTALL / LIVE UPDATE ---------------------------------------------------
DO_DEPLOY=0
DO_REBOOT=0
MARKER=""
if [ -f "$usb_root/deploy-ioniqapp-reboot" ]; then
    DO_DEPLOY=1; DO_REBOOT=1; MARKER="deploy-ioniqapp-reboot"
elif [ -f "$usb_root/deploy-ioniqapp" ]; then
    DO_DEPLOY=1; DO_REBOOT=0; MARKER="deploy-ioniqapp"
fi

if [ "$DO_DEPLOY" = "1" ]; then
    log "=== $MARKER start usb_root=$usb_root ==="

    if [ ! -d "$usb_root/ioniqapp" ]; then
        log "ERROR: missing ioniqapp/ directory on stick - unit untouched"
        exit 1
    fi

    if [ -f "$usb_root/ioniqapp/SHA256SUMS" ] && command -v sha256sum >/dev/null 2>&1; then
        if ! ( cd "$usb_root/ioniqapp" && sha256sum -c SHA256SUMS >> "$LOG" 2>&1 ); then
            log "ERROR: ioniqapp/SHA256SUMS check FAILED - unit untouched"
            exit 1
        fi
        log "ioniqapp/SHA256SUMS verified OK"
    fi

    # Preflight: verify ALL 5 stock QML hashes match before modifying /rw_data/ioniqapp
    if [ -f "$usb_root/ioniqapp/qml/qml_stock.sha256" ]; then
        STOCK_MENU_SHA=""
        STOCK_HOME_SHA=""
        STOCK_CONFIRM_PROFILE_SHA=""
        STOCK_CONFIRM_SHA=""
        STOCK_STATUSBAR_SHA=""
        . "$usb_root/ioniqapp/qml/qml_stock.sha256"
        DST_MENU=/app/share/AppHomeScreen/qml_eco3.0/component/QMenuPageNoDrag.qml
        DST_HOME=/app/share/AppHomeScreen/qml_eco3.0/HomeScreen/QHMI_HomeScreenMain_Advanced.qml
        DST_CPROF=/app/share/AppStandbyClock/qml_eco3.0/Screen_AppStandbyClock_Confirm_Profile.qml
        DST_CSIMP=/app/share/AppStandbyClock/qml_eco3.0/Screen_AppStandbyClock_Confirm.qml
        DST_SBAR=/app/share/Statusbar/qml_eco3.0/main.qml
        WAS_INSTALLED=0
        [ -x /rw_data/ioniqapp/bin/ioniqapp-boot.sh ] && WAS_INSTALLED=1
        for _m in "$DST_HOME" "$DST_MENU" "$DST_CPROF" "$DST_CSIMP" "$DST_SBAR"; do
            while grep -qF " $_m " /proc/mounts 2>/dev/null; do umount -l "$_m" 2>/dev/null || break; done
        done
        PREFLIGHT_OK=1
        cur_menu=$(sha256sum "$DST_MENU" 2>/dev/null | awk '{print $1}')
        cur_home=$(sha256sum "$DST_HOME" 2>/dev/null | awk '{print $1}')
        cur_cprof=$(sha256sum "$DST_CPROF" 2>/dev/null | awk '{print $1}')
        cur_csimp=$(sha256sum "$DST_CSIMP" 2>/dev/null | awk '{print $1}')
        cur_sbar=$(sha256sum "$DST_SBAR" 2>/dev/null | awk '{print $1}')
        if [ -z "$STOCK_MENU_SHA" ] || [ "$cur_menu" != "$STOCK_MENU_SHA" ]; then
            log "REFUSED: QMenuPageNoDrag.qml sha mismatch ($cur_menu != $STOCK_MENU_SHA)"
            PREFLIGHT_OK=0
        fi
        if [ -z "$STOCK_HOME_SHA" ] || [ "$cur_home" != "$STOCK_HOME_SHA" ]; then
            log "REFUSED: QHMI_HomeScreenMain_Advanced.qml sha mismatch ($cur_home != $STOCK_HOME_SHA)"
            PREFLIGHT_OK=0
        fi
        if [ -f "$DST_CPROF" ] && { [ -z "$STOCK_CONFIRM_PROFILE_SHA" ] || [ "$cur_cprof" != "$STOCK_CONFIRM_PROFILE_SHA" ]; }; then
            log "REFUSED: Confirm_Profile.qml sha mismatch ($cur_cprof != $STOCK_CONFIRM_PROFILE_SHA)"
            PREFLIGHT_OK=0
        fi
        if [ -f "$DST_CSIMP" ] && { [ -z "$STOCK_CONFIRM_SHA" ] || [ "$cur_csimp" != "$STOCK_CONFIRM_SHA" ]; }; then
            log "REFUSED: Confirm.qml sha mismatch ($cur_csimp != $STOCK_CONFIRM_SHA)"
            PREFLIGHT_OK=0
        fi
        if [ -f "$DST_SBAR" ] && [ -n "$STOCK_STATUSBAR_SHA" ] && [ "$cur_sbar" != "$STOCK_STATUSBAR_SHA" ]; then
            log "REFUSED: Statusbar/main.qml sha mismatch ($cur_sbar != $STOCK_STATUSBAR_SHA)"
            PREFLIGHT_OK=0
        fi
        if [ "$PREFLIGHT_OK" != "1" ]; then
            # Restore existing install mounts if we unmounted them during preflight
            [ "$WAS_INSTALLED" = "1" ] && /bin/sh /rw_data/ioniqapp/bin/ioniqapp-boot.sh start 2>/dev/null || true
            exit 1
        fi
        log "preflight QML stock SHA verified OK (all 5 files)"
    fi

    # Stop previous daemons cleanly (waits for exit + SIGKILL) before replacing files
    [ -x /rw_data/ioniqapp/bin/ioniqapp-boot.sh ] && /bin/sh /rw_data/ioniqapp/bin/ioniqapp-boot.sh stop 2>/dev/null || true
    for _m in \
        /app/share/AppHomeScreen/qml_eco3.0/HomeScreen/QHMI_HomeScreenMain_Advanced.qml \
        /app/share/AppHomeScreen/qml_eco3.0/component/QMenuPageNoDrag.qml \
        /app/share/AppStandbyClock/qml_eco3.0/Screen_AppStandbyClock_Confirm_Profile.qml \
        /app/share/AppStandbyClock/qml_eco3.0/Screen_AppStandbyClock_Confirm.qml \
        /app/share/Statusbar/qml_eco3.0/main.qml; do
        while grep -qF " $_m " /proc/mounts 2>/dev/null; do umount -l "$_m" 2>/dev/null || break; done
    done

    mkdir -p /rw_data/ioniqapp/bin /rw_data/ioniqapp/ui /rw_data/ioniqapp/qml /rw_data/ioniqapp/home
    rm -rf /rw_data/ioniqapp/omp /rw_data/ioniqapp/bin/omp 2>/dev/null || true
    # Atomic binary copy (avoids ETXTBSY even if an old binary inode is still mapped)
    COPY_OK=1
    for f in "$usb_root/ioniqapp/bin/"*; do
        [ -f "$f" ] || continue
        bn=${f##*/}
        if ! cp -f "$f" "/rw_data/ioniqapp/bin/$bn.new" || ! chmod 755 "/rw_data/ioniqapp/bin/$bn.new" || ! mv -f "/rw_data/ioniqapp/bin/$bn.new" "/rw_data/ioniqapp/bin/$bn"; then
            log "ERROR: failed to install bin/$bn"
            COPY_OK=0
        fi
    done
    cp -f "$usb_root/ioniqapp/ui/"* /rw_data/ioniqapp/ui/ || COPY_OK=0
    cp -f "$usb_root/ioniqapp/qml/"* /rw_data/ioniqapp/qml/ || COPY_OK=0
    if [ "$COPY_OK" != "1" ]; then
        log "ERROR: file copy failed - keeping marker intact"
        exit 1
    fi
    chmod 755 /rw_data/ioniqapp/bin/*
    chmod 644 /rw_data/ioniqapp/ui/* /rw_data/ioniqapp/qml/*
    printf '0\n' > /rw_data/ioniqapp/boot_attempts 2>/dev/null || true
    chmod 644 /rw_data/ioniqapp/boot_attempts 2>/dev/null || true
    if command -v chsmack >/dev/null 2>&1; then
        for _p in /rw_data/ioniqapp /rw_data/ioniqapp/bin /rw_data/ioniqapp/ui /rw_data/ioniqapp/qml /rw_data/ioniqapp/home /rw_data/ioniqapp/boot_attempts /rw_data/ioniqapp/bin/* /rw_data/ioniqapp/ui/* /rw_data/ioniqapp/qml/*; do
            [ -e "$_p" ] && chsmack -a '_' "$_p" 2>/dev/null || true
        done
    fi
    # Seed sinon-busybox (for udhcpc/wget) into /rw_data/ioniqapp/bin/busybox if present on stick
    if [ ! -x /rw_data/ioniqapp/bin/busybox ] && [ -f "$usb_root/sinon-busybox" ]; then
        cp -f "$usb_root/sinon-busybox" /rw_data/ioniqapp/bin/busybox.new 2>/dev/null && \
        chmod 755 /rw_data/ioniqapp/bin/busybox.new 2>/dev/null && \
        mv -f /rw_data/ioniqapp/bin/busybox.new /rw_data/ioniqapp/bin/busybox 2>/dev/null && \
        { command -v chsmack >/dev/null 2>&1 && chsmack -a '_' /rw_data/ioniqapp/bin/busybox 2>/dev/null || true; } && \
        log "seeded /rw_data/ioniqapp/bin/busybox from stick"
    fi

    # Seed dropbearmulti & authorized_keys into /rw_data/lan if present on stick and missing on unit
    mkdir -p /rw_data/lan 2>/dev/null || true
    if [ ! -x /rw_data/lan/dropbearmulti ] && [ -f "$usb_root/dropbearmulti" ]; then
        cp -f "$usb_root/dropbearmulti" /rw_data/lan/dropbearmulti 2>/dev/null && chmod 700 /rw_data/lan/dropbearmulti 2>/dev/null
        log "seeded /rw_data/lan/dropbearmulti from stick"
    fi
    if [ ! -s /rw_data/lan/authorized_keys ] && [ -s "$usb_root/authorized_keys" ]; then
        cp -f "$usb_root/authorized_keys" /rw_data/lan/authorized_keys 2>/dev/null && chmod 600 /rw_data/lan/authorized_keys 2>/dev/null
        log "seeded /rw_data/lan/authorized_keys from stick"
    fi

    # Install systemd boot unit only if missing or changed (remounts / back to ro right after!)
    NEED_SVC=0
    if [ ! -f /etc/systemd/system/ioniqapp.service ] || [ ! -L /etc/systemd/system/multi-user.target.wants/ioniqapp.service ]; then
        NEED_SVC=1
    elif ! cmp -s "$usb_root/ioniqapp/systemd/ioniqapp.service" /etc/systemd/system/ioniqapp.service 2>/dev/null; then
        NEED_SVC=1
    fi
    if [ "$NEED_SVC" = "1" ]; then
        mount -o remount,rw / 2>/dev/null || true
        mkdir -p /etc/systemd/system/multi-user.target.wants
        cp -f "$usb_root/ioniqapp/systemd/ioniqapp.service" /etc/systemd/system/ioniqapp.service
        chmod 644 /etc/systemd/system/ioniqapp.service 2>/dev/null || true
        command -v chsmack >/dev/null 2>&1 && chsmack -a '_' /etc/systemd/system/ioniqapp.service 2>/dev/null || true
        ln -sf ../ioniqapp.service /etc/systemd/system/multi-user.target.wants/ioniqapp.service
        systemctl daemon-reload 2>/dev/null || true
        "$BB" sync 2>/dev/null || sync 2>/dev/null || true
        mount -o remount,ro / 2>/dev/null || true
        log "installed/updated ioniqapp.service"
    else
        log "ioniqapp.service already up to date"
    fi

    mv "$usb_root/$MARKER" "$usb_root/$MARKER.done" 2>/dev/null || true

    if [ "$DO_REBOOT" = "1" ]; then
        log "installed /rw_data/ioniqapp -> rebooting as requested"
        reboot_hu
        exit 0
    fi

    # Start daemon + bind-mount QML live and reload AppHomeScreen (~3s, zero reboot!)
    /bin/sh /rw_data/ioniqapp/bin/ioniqapp-boot.sh start
    sleep 1
    health=$("$BB" wget -qO- http://127.0.0.1:8787/health 2>/dev/null || echo "no-wget")
    log "daemon health: $health"
    pkill -x AppHomeScreen 2>/dev/null || true
    log "DONE: IONIQ Control installed & Home Screen reloaded (no reboot needed!)"
    cat /tmp/ioniqapp-boot.log >> "$LOG" 2>/dev/null || true
    "$BB" sync 2>/dev/null || sync 2>/dev/null || true
    if [ -f "$usb_root/payload.carplay.sh" ]; then
        exec /bin/sh "$usb_root/payload.carplay.sh" "$usb_root"
    fi
    exit 0
fi

# ---- Hand over to existing CarPlay / Wi-Fi payload if present ----------------
if [ -f "$usb_root/payload.carplay.sh" ]; then
    exec /bin/sh "$usb_root/payload.carplay.sh" "$usb_root"
fi
if [ -f "$usb_root/payload.wifi.sh" ]; then
    exec /bin/sh "$usb_root/payload.wifi.sh" "$usb_root"
fi
log "no ioniqapp marker and no chained payload - nothing to do"
