#!/usr/bin/env bash
# make-release.sh - Assemble the IONIQ Tools release directory/tarball (install.sh + usb/ + docs)
# AND ready-to-unzip zero-build USB stick packages (IONIQ-Tools-USB-*.zip).
#
# Zero proprietary Hyundai/LG files are included: stock QML is anchor-patched on-car via ioniq-qmlpatch.
#
# Usage: scripts/make-release.sh [--out DIR] [--zips-dir DIR] [--no-archive] [--no-zips]
set -euo pipefail

D=$(cd "$(dirname "$0")/.." && pwd)
OUT=""
ZIPS_DIR=""
ARCHIVE=1
MAKE_ZIPS=1

while [ $# -gt 0 ]; do
    case "$1" in
        --out)        OUT=${2:?}; shift 2 ;;
        --zips-dir)   ZIPS_DIR=${2:?}; shift 2 ;;
        --no-archive) ARCHIVE=0; MAKE_ZIPS=0; shift ;;
        --no-zips)    MAKE_ZIPS=0; shift ;;
        *) echo "usage: $0 [--out DIR] [--zips-dir DIR] [--no-archive] [--no-zips]" >&2; exit 2 ;;
    esac
done

V=$(cd "$D" && git describe --tags --always --dirty 2>/dev/null || date +%Y-%m-%d)
[ -n "$OUT" ] || OUT="$D/dist/ioniqApp-$V"
[ -n "$ZIPS_DIR" ] || ZIPS_DIR="$(dirname "$OUT")"

B="$D/build/release/ioniqapp"

# Rebuild automatically if bundle is missing or older than any source file
NEED_BUILD=0
for req in "$B/bin/ioniqappd" "$B/bin/ioniqtermd" "$B/bin/ioniq-qmlpatch" "$B/bin/ioniq-autoheat" "$B/bin/ioniq-autoheat.sh" "$B/bin/collect_logs.sh" "$B/payload.sh" "$B/SHA256SUMS"; do
    [ -s "$req" ] || { NEED_BUILD=1; break; }
done
if [ "$NEED_BUILD" -eq 0 ]; then
    if [ -n "$(find "$D/backend" "$D/ui" "$D/systemd" "$D/deploy/payload.sh" "$D/Makefile" -type f -newer "$B/SHA256SUMS" 2>/dev/null | head -n 1)" ]; then
        NEED_BUILD=1
    fi
fi
if [ "$NEED_BUILD" -eq 1 ]; then
    make -C "$D" release
fi

# Safety guards: zero proprietary QML files and zero 0-byte files (kernel 4.1 exFAT safety)
if [ -d "$B/qml" ]; then
    echo "SECURITY ERROR: $B/qml exists! Public releases must not bundle firmware QML files." >&2
    exit 1
fi
zero_files=$(find "$B" -type f -size 0)
if [ -n "$zero_files" ]; then
    echo "ERROR: 0-byte files detected in $B (unsafe for kernel 4.1 exFAT):" >&2
    echo "$zero_files" >&2
    exit 1
fi

sha256_run() {
    if command -v shasum >/dev/null 2>&1; then
        shasum -a 256 "$@"
    elif command -v sha256sum >/dev/null 2>&1; then
        sha256sum "$@"
    else
        echo "error: neither 'shasum' nor 'sha256sum' found" >&2
        return 1
    fi
}

rm -rf "$OUT"
mkdir -p "$OUT/usb" "$OUT/docs"
install -m 755 "$D/deploy/payload.sh" "$OUT/usb/payload.sh"
cp -R "$B" "$OUT/usb/ioniqapp"
find "$OUT/usb" -name '._*' -delete 2>/dev/null || true
chmod 755 "$OUT/usb/ioniqapp/bin/"*
chmod 644 "$OUT/usb/ioniqapp/ui/"* "$OUT/usb/ioniqapp/systemd/"* "$OUT/usb/ioniqapp/SHA256SUMS"

install -m 755 "$D/install.sh" "$OUT/install.sh"
install -m 755 "$D/uninstall.sh" "$OUT/uninstall.sh"
for f in README.md CHANGELOG.md AGENTS.md docs/INSTALL.md docs/REPORTING-ISSUES.md docs/ARCHITECTURE.md docs/ADDONS.md LICENSE; do
    if [ -s "$D/$f" ]; then
        install -m 644 "$D/$f" "$OUT/$f"
    fi
done

( cd "$OUT/usb/ioniqapp" && sha256_run -c SHA256SUMS >/dev/null )
( cd "$OUT/usb" && find . -type f ! -name SHA256SUMS | sed 's|^\./||' | sort | xargs sh -c 'if command -v shasum >/dev/null 2>&1; then shasum -a 256 "$@"; else sha256sum "$@"; fi' _ > SHA256SUMS )
( cd "$OUT" && find usb -type f | sort | xargs sh -c 'if command -v shasum >/dev/null 2>&1; then shasum -a 256 "$@"; else sha256sum "$@"; fi' _ > SHA256SUMS )
( cd "$OUT" && sha256_run -c SHA256SUMS >/dev/null && echo "SHA256SUMS OK: $OUT" )

if [ "$ARCHIVE" = 1 ]; then
    ( cd "$(dirname "$OUT")" && COPYFILE_DISABLE=1 tar -czf "$(basename "$OUT").tar.gz" "$(basename "$OUT")" )
    echo "archive: $OUT.tar.gz"
fi

if [ "$MAKE_ZIPS" = 1 ]; then
    mkdir -p "$ZIPS_DIR"
    python3 - "$OUT/usb" "$ZIPS_DIR" "$D" "$V" <<'PYEOF'
import os, stat, sys, zipfile

usb_dir, zips_dir, repo_dir, ver = sys.argv[1:5]

INSTALL_README = f"""IONIQ Tools / ioniqApp ({ver}) — Ready-to-Use USB Stick Package
=================================================================
Native OOTB IONIQ Control + Terminal suite for rooted Hyundai/Kia Gen5W_L (eco3.0, 1920x720)

HOW TO INSTALL OR UPDATE (LIVE ~5 SECONDS · NO REBOOT · NO TERMINAL NEEDED):
  1. Copy ALL files and folders from this zip ('payload.sh', 'ioniqapp',
     'deploy-ioniqapp') directly onto the main (top) folder of your
     FAT32/exFAT jailbreak USB stick (for example E:\\payload.sh, NOT in a subfolder).
     - Coexisting with addioCable (Wireless CarPlay / Android Auto)?
       With addioCable v1.1.9+ and IONIQ Tools v2.2.0+, simply unzip BOTH packages
       onto the same USB stick root in EITHER order (click Replace on 'payload.sh' —
       no renaming needed!). Both tools chain automatically!
  2. In your car (parked, car ON in READY mode, Home screen finished loading):
     Plug the USB stick into the front USB data port.
  3. Wait ~5-10 seconds (NO reboot unless addioCable is also deploying):
     - If your car software isn't compatible, it changes NOTHING and writes why
       to 'IONIQAPP-INSTALL.log' on the stick.
     - If compatible, a popup "IONIQ Tools - Installed" appears and the Home screen
       reloads live!
  4. Unplug the USB stick, swipe to the last Home screen page, and tap
     'IONIQ Control' or 'Terminal'!

HOW TO COLLECT LOGS FOR A BUG REPORT (NO REBOOT):
  - After installing, 'collect-ioniqapp' is already armed on the USB stick for your
    next plug-in — or tap 'Tools & Logs -> Export All to USB' right inside IONIQ Control,
    or download 'IONIQ-Tools-USB-Collect-Logs.zip'.

HOW TO UNINSTALL LATER (100% BACK TO FACTORY, NO REBOOT):
  - Download 'IONIQ-Tools-USB-Uninstall.zip' (or create a file named
    'uninstall-ioniqapp.txt' on your USB stick) and plug it into the car for ~5 seconds.

Source code, documentation & issue tracker:
  https://github.com/LocalPaperAI/ioniqApp
"""

COLLECT_README = f"""IONIQ Tools / ioniqApp ({ver}) — 1-Step Privacy-Safe Log Collector USB Package
===============================================================================

HOW TO COLLECT DIAGNOSTIC LOGS (~10 SECONDS · NO REBOOT · CHANGES NOTHING):
  1. Copy ALL files and folders from this zip ('payload.sh', 'ioniqapp',
     'collect-ioniqapp') directly onto the main (top) folder of your FAT32/exFAT
     jailbreak USB stick.
     - Tip: With addioCable v1.1.9+ and IONIQ Tools v2.2.0+, you can unzip onto an
       existing addioCable stick in either order (click Replace on 'payload.sh' — no
       renaming needed!).
  2. Turn your car ON (READY mode, parked) right after reproducing the issue.
  3. Plug the USB stick into the car's front USB data port and wait ~10-15 seconds
     until the car screen pops up "IONIQ Tools - Logs Ready".
  4. Unplug the USB stick, plug it into your computer/phone, and drag-and-drop
     'ioniqApp-bugreport.txt' directly into your GitHub Issue:
       https://github.com/LocalPaperAI/ioniqApp/issues/new/choose

PRIVACY:
  All Wi-Fi passwords/PSKs, SSH keys, VINs, phone numbers, and unique device MAC
  addresses are automatically redacted before the report is written to the USB stick.
"""

UNINSTALL_README = f"""IONIQ Tools / ioniqApp ({ver}) — 1-Step Factory Uninstall USB Package
======================================================================

HOW TO UNINSTALL (LIVE ~5 SECONDS · NO REBOOT · 100% BACK TO FACTORY):
  1. Copy ALL files from this zip ('payload.sh', 'ioniqapp', 'uninstall-ioniqapp')
     directly onto the main (top) folder of your FAT32/exFAT jailbreak USB stick.
  2. Turn your car ON (parked, Home screen loaded) and plug the USB stick into
     the car's front USB data port.
  3. Wait ~5-10 seconds — IONIQ Control & Terminal are completely removed, the
     Home screen reloads live without rebooting, and 'IONIQAPP-UNINSTALLED.txt'
     is written on the USB stick.
  4. Unplug the USB stick. Done!

Source code & documentation:
  https://github.com/LocalPaperAI/ioniqApp
"""

def add_file(zf, arcname, src_path, exec_bit=False):
    st = os.stat(src_path)
    zi = zipfile.ZipInfo.from_file(src_path, arcname)
    zi.compress_type = zipfile.ZIP_DEFLATED
    mode = 0o755 if (exec_bit or (st.st_mode & stat.S_IXUSR)) else 0o644
    zi.external_attr = (stat.S_IFREG | mode) << 16
    with open(src_path, "rb") as f:
        zf.writestr(zi, f.read(), compress_type=zipfile.ZIP_DEFLATED)

def add_text(zf, arcname, text):
    zi = zipfile.ZipInfo(arcname, (2026, 12, 22, 12, 0, 0))
    zi.compress_type = zipfile.ZIP_DEFLATED
    zi.external_attr = (stat.S_IFREG | 0o644) << 16
    zf.writestr(zi, text.encode("utf-8"), compress_type=zipfile.ZIP_DEFLATED)

# 1. IONIQ-Tools-USB-Install.zip
inst_path = os.path.join(zips_dir, "IONIQ-Tools-USB-Install.zip")
with zipfile.ZipFile(inst_path, "w", compression=zipfile.ZIP_DEFLATED) as zf:
    add_text(zf, "README-FIRST.txt", INSTALL_README)
    for root, dirs, files in os.walk(usb_dir):
        dirs.sort()
        for fn in sorted(files):
            if fn.startswith("._"):
                continue
            full = os.path.join(root, fn)
            rel = os.path.relpath(full, usb_dir).replace(os.sep, "/")
            if rel == "SHA256SUMS":
                continue
            add_file(zf, rel, full)
    # Non-empty 2-byte marker avoids 0-byte cluster issues on Linux 4.1 exFAT
    add_text(zf, "deploy-ioniqapp", "1\n")
    lic = os.path.join(repo_dir, "LICENSE")
    if os.path.isfile(lic):
        add_file(zf, "LICENSE", lic)
print(f"usb-zip: {inst_path} ({os.path.getsize(inst_path)} B)")

# 2. IONIQ-Tools-USB-Collect-Logs.zip
col_path = os.path.join(zips_dir, "IONIQ-Tools-USB-Collect-Logs.zip")
with zipfile.ZipFile(col_path, "w", compression=zipfile.ZIP_DEFLATED) as zf:
    add_text(zf, "README-FIRST.txt", COLLECT_README)
    add_file(zf, "payload.sh", os.path.join(usb_dir, "payload.sh"), exec_bit=True)
    add_file(zf, "ioniqapp/payload.sh", os.path.join(usb_dir, "payload.sh"), exec_bit=True)
    add_file(zf, "ioniqapp/bin/collect_logs.sh", os.path.join(usb_dir, "ioniqapp", "bin", "collect_logs.sh"), exec_bit=True)
    add_file(zf, "ioniqapp/bin/ioniq-popup.sh", os.path.join(usb_dir, "ioniqapp", "bin", "ioniq-popup.sh"), exec_bit=True)
    for fn in sorted(os.listdir(os.path.join(usb_dir, "ioniqapp", "bin"))):
        if fn == "ioniq-lang.sh" or (fn.startswith("lang_") and fn.endswith(".txt")):
            add_file(zf, "ioniqapp/bin/" + fn, os.path.join(usb_dir, "ioniqapp", "bin", fn))
    add_text(zf, "collect-ioniqapp", "1\n")
    lic = os.path.join(repo_dir, "LICENSE")
    if os.path.isfile(lic):
        add_file(zf, "LICENSE", lic)
print(f"usb-zip: {col_path} ({os.path.getsize(col_path)} B)")

# 3. IONIQ-Tools-USB-Uninstall.zip
uninst_path = os.path.join(zips_dir, "IONIQ-Tools-USB-Uninstall.zip")
with zipfile.ZipFile(uninst_path, "w", compression=zipfile.ZIP_DEFLATED) as zf:
    add_text(zf, "README-FIRST.txt", UNINSTALL_README)
    add_file(zf, "payload.sh", os.path.join(usb_dir, "payload.sh"), exec_bit=True)
    add_file(zf, "ioniqapp/payload.sh", os.path.join(usb_dir, "payload.sh"), exec_bit=True)
    add_file(zf, "ioniqapp/bin/ioniq-popup.sh", os.path.join(usb_dir, "ioniqapp", "bin", "ioniq-popup.sh"), exec_bit=True)
    add_text(zf, "uninstall-ioniqapp", "1\n")
    lic = os.path.join(repo_dir, "LICENSE")
    if os.path.isfile(lic):
        add_file(zf, "LICENSE", lic)
print(f"usb-zip: {uninst_path} ({os.path.getsize(uninst_path)} B)")
PYEOF

    ( cd "$ZIPS_DIR" && sha256_run IONIQ-Tools-USB-*.zip > SHA256SUMS.txt )
    echo "checksums: $ZIPS_DIR/SHA256SUMS.txt"
fi
