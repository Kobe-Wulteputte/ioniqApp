#!/usr/bin/env bash
# make_usb.sh - Arm a FAT/exFAT USB stick to install, live-update, or uninstall IONIQ Control.
# Coexists cleanly with ioniq6-carplay on the same stick (chains existing payload.sh -> payload.carplay.sh
# and keeps checksums inside ioniqapp/SHA256SUMS without touching CarPlay's root SHA256SUMS).
#
# Usage:
#   ./deploy/make_usb.sh /Volumes/IONIQ6
#   ./deploy/make_usb.sh --reboot /Volumes/IONIQ6
#   ./deploy/make_usb.sh --uninstall /Volumes/IONIQ6
set -euo pipefail

D=$(cd "$(dirname "$0")/.." && pwd)
MODE=install
NO_BUILD=0
while [ $# -gt 0 ]; do
    case "$1" in
        --uninstall) MODE=uninstall; shift ;;
        --reboot)    MODE=install-reboot; shift ;;
        --no-build)  NO_BUILD=1; shift ;;
        *)           break ;;
    esac
done

V=${1:?usage: $0 [--uninstall|--reboot|--no-build] /Volumes/<STICK>}
[ -d "$V" ] || { echo "Not a directory: $V" >&2; exit 1; }
[ -w "$V" ] || { echo "Not writable: $V" >&2; exit 1; }

# Preserve existing non-ioniqapp payload.sh (e.g. ioniq6-carplay) so all its markers still work
if [ -f "$V/payload.sh" ] && ! grep -q 'deploy-ioniqapp' "$V/payload.sh" 2>/dev/null; then
    cp -p "$V/payload.sh" "$V/payload.carplay.sh"
    echo "Preserved existing CarPlay payload -> $V/payload.carplay.sh (chained automatically)"
fi

rm -f "$V/deploy-ioniqapp" "$V/deploy-ioniqapp.done" \
      "$V/deploy-ioniqapp-reboot" "$V/deploy-ioniqapp-reboot.done" \
      "$V/uninstall-ioniqapp" "$V/uninstall-ioniqapp.done" \
      "$V/diag-ioniqapp" "$V/diag-ioniqapp.done"

COPYFILE_DISABLE=1 cp -X "$D/deploy/payload.sh" "$V/payload.sh" 2>/dev/null || cp "$D/deploy/payload.sh" "$V/payload.sh"

if [ "$MODE" = "uninstall" ]; then
    printf 'uninstall\n' > "$V/uninstall-ioniqapp"
    rm -f "$V/._uninstall-ioniqapp" "$V/._payload.sh" 2>/dev/null || true
    sync
    echo "Uninstall armed on $V (live rollback, no reboot)."
    exit 0
fi

# Always ensure release bundle is fresh unless --no-build was passed
if [ "$NO_BUILD" = "0" ] || [ ! -f "$D/build/release/ioniqapp/SHA256SUMS" ]; then
    make -C "$D" release
fi

rm -rf "$V/ioniqapp" "$V/ioniqapp-omp"
COPYFILE_DISABLE=1 cp -RX "$D/build/release/ioniqapp" "$V/ioniqapp" 2>/dev/null || cp -R "$D/build/release/ioniqapp" "$V/ioniqapp"
dot_clean -m "$V/ioniqapp" 2>/dev/null || true
find "$V/ioniqapp" -name '._*' -delete 2>/dev/null || true

# Fail explicitly if any 0-byte file exists under ioniqapp/ (kernel 4.1 exFAT fails sha256sum on 0-byte files)
zero_files=$(find "$V/ioniqapp" -type f -size 0)
if [ -n "$zero_files" ]; then
    echo "ERROR: 0-byte files detected in $V/ioniqapp (unsafe for kernel 4.1 exFAT):" >&2
    echo "$zero_files" >&2
    exit 1
fi

# Verify hashes directly on the stick
( cd "$V/ioniqapp" && shasum -a 256 -c SHA256SUMS >/dev/null )

if [ "$MODE" = "install-reboot" ]; then
    printf 'deploy-reboot\n' > "$V/deploy-ioniqapp-reboot"
    echo "USB stick armed on $V (deploy-ioniqapp-reboot + SHA256SUMS verified)."
else
    printf 'deploy\n' > "$V/deploy-ioniqapp"
    echo "USB stick armed on $V (deploy-ioniqapp live install/update + SHA256SUMS verified)."
fi

dot_clean -m "$V" 2>/dev/null || true
find "$V" -maxdepth 1 -name '._*' -delete 2>/dev/null || true
sync
echo "Next:"
echo "  1. Eject $V safely and insert it into the car (ignition/accessory ON)."
echo "  2. Wait ~5 seconds: IONIQ Control installs and reloads the Home screen live (no reboot needed)."
echo "  3. Swipe to the last Home page and tap 'IONIQ Control'."
echo "  Log on stick: IONIQAPP-INSTALL.log"
