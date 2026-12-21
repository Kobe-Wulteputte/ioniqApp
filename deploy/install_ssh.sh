#!/usr/bin/env bash
# install_ssh.sh - Install, live-update (~3s, no reboot), or uninstall IONIQ Control over SSH.
# Usage:
#   ./deploy/install_ssh.sh [user@host]          (default: sinon@192.168.68.150, PORT=2222)
#   ./deploy/install_ssh.sh --uninstall [user@host]
set -euo pipefail

D=$(cd "$(dirname "$0")/.." && pwd)
MODE=install
NO_BUILD=0
while [ $# -gt 0 ]; do
    case "$1" in
        --uninstall) MODE=uninstall; shift ;;
        --no-build)  NO_BUILD=1; shift ;;
        *)           break ;;
    esac
done

TARGET=${1:-${IONIQ6_TARGET:-sinon@192.168.68.150}}
PORT=${SSH_PORT:-2222}
SSH_OPTS=(-p "$PORT" -o ConnectTimeout=10)

if [ "$MODE" = "uninstall" ]; then
    echo "Uninstalling IONIQ Control from $TARGET (port $PORT)..."
    ssh "${SSH_OPTS[@]}" "$TARGET" 'sh -s' <<'EOF'
set -u
/bin/sh /rw_data/ioniqapp/bin/ioniqapp-boot.sh stop 2>/dev/null || true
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
    sync
    mount -o remount,ro / 2>/dev/null || true
fi
rm -rf /rw_data/ioniqapp
pkill -x AppHomeScreen 2>/dev/null || true
sync
echo "IONIQ Control uninstalled cleanly."
EOF
    exit 0
fi

if [ "$NO_BUILD" = "0" ] || [ ! -f "$D/build/release/ioniqapp/SHA256SUMS" ]; then
    echo "Building fresh release bundle..."
    make -C "$D" release
fi

echo "Deploying IONIQ Control to $TARGET (port $PORT)..."
REMOTE_SCRIPT='
set -eu
TMP=/tmp/ioniqapp-stage
rm -rf "$TMP"
mkdir -p "$TMP"
tar -C "$TMP" -xf -

if command -v sha256sum >/dev/null 2>&1 && [ -f "$TMP/ioniqapp/SHA256SUMS" ]; then
    ( cd "$TMP/ioniqapp" && sha256sum -c SHA256SUMS )
fi

# Preflight: verify all 5 stock QML hashes before replacing /rw_data/ioniqapp
if [ -f "$TMP/ioniqapp/qml/qml_stock.sha256" ]; then
    STOCK_MENU_SHA=""
    STOCK_HOME_SHA=""
    STOCK_CONFIRM_PROFILE_SHA=""
    STOCK_CONFIRM_SHA=""
    STOCK_STATUSBAR_SHA=""
    . "$TMP/ioniqapp/qml/qml_stock.sha256"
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
    PF_OK=1
    [ -n "$STOCK_MENU_SHA" ] && [ "$(sha256sum "$DST_MENU" | awk "{print \$1}")" = "$STOCK_MENU_SHA" ] || { echo "REFUSED: QMenuPageNoDrag.qml sha mismatch" >&2; PF_OK=0; }
    [ -n "$STOCK_HOME_SHA" ] && [ "$(sha256sum "$DST_HOME" | awk "{print \$1}")" = "$STOCK_HOME_SHA" ] || { echo "REFUSED: QHMI_HomeScreenMain_Advanced.qml sha mismatch" >&2; PF_OK=0; }
    if [ -f "$DST_CPROF" ]; then
        [ -n "$STOCK_CONFIRM_PROFILE_SHA" ] && [ "$(sha256sum "$DST_CPROF" | awk "{print \$1}")" = "$STOCK_CONFIRM_PROFILE_SHA" ] || { echo "REFUSED: Confirm_Profile.qml sha mismatch" >&2; PF_OK=0; }
    fi
    if [ -f "$DST_CSIMP" ]; then
        [ -n "$STOCK_CONFIRM_SHA" ] && [ "$(sha256sum "$DST_CSIMP" | awk "{print \$1}")" = "$STOCK_CONFIRM_SHA" ] || { echo "REFUSED: Confirm.qml sha mismatch" >&2; PF_OK=0; }
    fi
    if [ -f "$DST_SBAR" ] && [ -n "$STOCK_STATUSBAR_SHA" ]; then
        [ "$(sha256sum "$DST_SBAR" | awk "{print \$1}")" = "$STOCK_STATUSBAR_SHA" ] || { echo "REFUSED: Statusbar/main.qml sha mismatch" >&2; PF_OK=0; }
    fi
    if [ "$PF_OK" != "1" ]; then
        [ "$WAS_INSTALLED" = "1" ] && /bin/sh /rw_data/ioniqapp/bin/ioniqapp-boot.sh start 2>/dev/null || true
        rm -rf "$TMP"
        exit 1
    fi
fi

# Stop previous instance cleanly before updating files
[ -x /rw_data/ioniqapp/bin/ioniqapp-boot.sh ] && /bin/sh /rw_data/ioniqapp/bin/ioniqapp-boot.sh stop 2>/dev/null || true

mkdir -p /rw_data/ioniqapp/bin /rw_data/ioniqapp/ui /rw_data/ioniqapp/qml /rw_data/ioniqapp/home
for f in "$TMP/ioniqapp/bin/"*; do
    [ -f "$f" ] || continue
    bn=${f##*/}
    cp -f "$f" "/rw_data/ioniqapp/bin/$bn.new"
    chmod 755 "/rw_data/ioniqapp/bin/$bn.new"
    mv -f "/rw_data/ioniqapp/bin/$bn.new" "/rw_data/ioniqapp/bin/$bn"
done
cp -f "$TMP/ioniqapp/ui/"* /rw_data/ioniqapp/ui/
cp -f "$TMP/ioniqapp/qml/"* /rw_data/ioniqapp/qml/
chmod 755 /rw_data/ioniqapp/bin/*
chmod 644 /rw_data/ioniqapp/ui/* /rw_data/ioniqapp/qml/*
printf "0\n" > /rw_data/ioniqapp/boot_attempts 2>/dev/null || true
chmod 644 /rw_data/ioniqapp/boot_attempts 2>/dev/null || true
if command -v chsmack >/dev/null 2>&1; then
    for _p in /rw_data/ioniqapp /rw_data/ioniqapp/bin /rw_data/ioniqapp/ui /rw_data/ioniqapp/qml /rw_data/ioniqapp/home /rw_data/ioniqapp/boot_attempts /rw_data/ioniqapp/bin/* /rw_data/ioniqapp/ui/* /rw_data/ioniqapp/qml/*; do
        [ -e "$_p" ] && chsmack -a "_" "$_p" 2>/dev/null || true
    done
fi

# Install/update systemd boot unit only if missing or changed
if [ ! -f /etc/systemd/system/ioniqapp.service ] || [ ! -L /etc/systemd/system/multi-user.target.wants/ioniqapp.service ] || ! cmp -s "$TMP/ioniqapp/systemd/ioniqapp.service" /etc/systemd/system/ioniqapp.service 2>/dev/null; then
    mount -o remount,rw / 2>/dev/null || true
    mkdir -p /etc/systemd/system/multi-user.target.wants
    cp -f "$TMP/ioniqapp/systemd/ioniqapp.service" /etc/systemd/system/ioniqapp.service
    chmod 644 /etc/systemd/system/ioniqapp.service 2>/dev/null || true
    command -v chsmack >/dev/null 2>&1 && chsmack -a "_" /etc/systemd/system/ioniqapp.service 2>/dev/null || true
    ln -sf ../ioniqapp.service /etc/systemd/system/multi-user.target.wants/ioniqapp.service
    systemctl daemon-reload 2>/dev/null || true
    sync
    mount -o remount,ro / 2>/dev/null || true
fi

# Start daemon + bind-mount QML now
/bin/sh /rw_data/ioniqapp/bin/ioniqapp-boot.sh start
rm -rf "$TMP"

# Restart AppHomeScreen so the updated UI appears immediately (~3s, no reboot)
pkill -x AppHomeScreen 2>/dev/null || true
sync
sleep 1
echo "IONIQ Control live!"
tail -10 /tmp/ioniqapp-boot.log 2>/dev/null || true
'
COPYFILE_DISABLE=1 tar --no-xattrs -C "$D/build/release" -cf - ioniqapp | ssh "${SSH_OPTS[@]}" "$TARGET" "$REMOTE_SCRIPT"
