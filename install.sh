#!/usr/bin/env bash
# install.sh - Guided USB installer, updater, log-collector & uninstaller for IONIQ Tools (ioniqApp).
# Coexists cleanly with addioCable (ioniq6-carplay) on the same USB stick: automatically preserves
# an existing addioCable payload.sh -> payload.carplay.sh and chains it.
#
# Works both from a pre-built release folder (contains usb/) and directly from the git repo.
#
# Usage:
#   ./install.sh                           (guided: auto-detects USB stick, builds if needed)
#   ./install.sh [/path/to/USB]            (install or live-update onto a specific USB stick)
#   ./install.sh --reboot [/path/to/USB]   (install/update and reboot the head unit)
#   ./install.sh --rebuild [/path/to/USB]  (force fresh build before writing USB stick)
#   ./install.sh --collect [/path/to/USB]  (arm 1-step privacy-redacted log collector, no reboot)
#   ./install.sh --uninstall [/path/to/USB](arm 1-step live factory uninstall, no reboot)
set -euo pipefail

D=$(cd "$(dirname "$0")" && pwd)
MODE=install
REBUILD=0
NO_BUILD=0
V=""

usage() {
    cat <<'EOF'
IONIQ Tools (ioniqApp) installer — Native OOTB Control Suite & Terminal for Hyundai/Kia Gen5W_L

Usage:
  ./install.sh                             Guided live install or update (auto-detects USB stick)
  ./install.sh /path/to/USB                Live install or update onto a specific USB stick (no reboot)
  ./install.sh --reboot [/path/to/USB]     Install/update and reboot the head unit cleanly
  ./install.sh --rebuild [/path/to/USB]    Force a fresh build before copying to the USB stick
  ./install.sh --collect [/path/to/USB]    Prepare USB stick to collect privacy-redacted logs (no reboot)
  ./install.sh --uninstall [/path/to/USB]  Prepare USB stick to completely uninstall IONIQ Tools (no reboot)

Need to uninstall? You can also run: ./uninstall.sh
EOF
}

sha256_check() {
    if command -v shasum >/dev/null 2>&1; then
        shasum -a 256 -c "$1" >/dev/null
    elif command -v sha256sum >/dev/null 2>&1; then
        sha256sum -c "$1" >/dev/null
    else
        echo "error: neither 'shasum' nor 'sha256sum' is installed" >&2
        return 1
    fi
}

pick_usb_stick() {
    local action_label="$1"
    local candidates=()
    local priority=()
    local root v bn

    for root in /Volumes /media/"${USER:-}" /run/media/"${USER:-}" /mnt; do
        [ -d "$root" ] || continue
        for v in "$root"/*; do
            [ -d "$v" ] && [ -w "$v" ] || continue
            bn=$(basename "$v")
            case "$bn" in
                "Macintosh HD"*|"Preboot"|"Recovery"|"Update"|"VM"|"Data"|"Time Machine"*|".timemachine"|"com.apple."*) continue ;;
            esac
            if [ -f "$v/payload.sh" ] || [ -d "$v/ioniqapp" ] || [ -d "$v/iap2" ] || [ -f "$v/sinon-busybox" ] || [ -f "$v/busybox" ]; then
                priority+=("$v")
            else
                candidates+=("$v")
            fi
        done
    done

    local all=("${priority[@]+"${priority[@]}"}" "${candidates[@]+"${candidates[@]}"}")

    if [ "${#all[@]}" -eq 0 ]; then
        echo "No writable USB stick was detected automatically." >&2
        echo "" >&2
        echo "Plug in your FAT32/exFAT jailbreak USB stick and re-run:" >&2
        echo "  ./install.sh" >&2
        echo "Or pass the USB folder path directly, for example:" >&2
        echo "  ./install.sh /Volumes/YOUR_USB_NAME      (macOS)" >&2
        echo "  ./install.sh /media/$USER/YOUR_USB_NAME  (Linux)" >&2
        exit 1
    fi

    if [ ! -t 0 ]; then
        if [ "${#priority[@]}" -eq 1 ]; then
            V="${priority[0]}"
            echo "Auto-selected USB stick: $V"
            return 0
        fi
        echo "error: pass the USB stick path explicitly in non-interactive mode (e.g. ./install.sh /Volumes/<STICK>)" >&2
        exit 2
    fi

    if [ "${#priority[@]}" -eq 1 ] && [ "${#candidates[@]}" -eq 0 ]; then
        V="${priority[0]}"
        printf 'Found jailbreak USB stick: "%s"\n' "$V"
        printf 'Use this USB stick to %s? [Y/n] ' "$action_label"
        read -r ans
        case "${ans:-y}" in
            [yY]|[yY][eE][sS]|"") return 0 ;;
            *) echo "Cancelled."; exit 1 ;;
        esac
    fi

    echo "Select the USB stick to $action_label:"
    local i=1 tag
    for v in "${all[@]}"; do
        tag=""
        if [ -f "$v/payload.sh" ] || [ -d "$v/ioniqapp" ] || [ -d "$v/iap2" ] || [ -f "$v/sinon-busybox" ] || [ -f "$v/busybox" ]; then
            tag=" (detected jailbreak / IONIQ / addioCable stick)"
        fi
        echo "  $i) $v$tag"
        i=$((i + 1))
    done
    while :; do
        printf "Enter number [1-%d] (or q to quit): " "${#all[@]}"
        read -r sel
        case "$sel" in
            q|Q) echo "Cancelled."; exit 1 ;;
            ''|*[!0-9]*) echo "Please enter a number between 1 and ${#all[@]}." ;;
            *)
                if [ "$sel" -ge 1 ] && [ "$sel" -le "${#all[@]}" ]; then
                    V="${all[$((sel - 1))]}"
                    return 0
                fi
                echo "Please enter a number between 1 and ${#all[@]}."
                ;;
        esac
    done
}

check_build_tools() {
    local missing=()
    command -v zig >/dev/null 2>&1 || missing+=("zig")
    command -v python3 >/dev/null 2>&1 || missing+=("python3")
    if ! command -v /opt/homebrew/opt/llvm/bin/llvm-objdump >/dev/null 2>&1 && \
       ! command -v llvm-objdump >/dev/null 2>&1 && \
       ! command -v objdump >/dev/null 2>&1; then
        missing+=("llvm-objdump/objdump")
    fi
    if [ "${#missing[@]}" -gt 0 ]; then
        echo "error: missing required build tool(s): ${missing[*]}" >&2
        echo "" >&2
        echo "Tip: You don't need to build from source! Download the ready-to-use USB zip" >&2
        echo "straight from GitHub Releases (IONIQ-Tools-USB-Install.zip) and unzip onto your USB stick:" >&2
        echo "  https://github.com/LocalPaperAI/ioniqApp/releases/latest" >&2
        echo "" >&2
        echo "Or to build from source, install once (zero car firmware files needed!):" >&2
        echo "  macOS (Homebrew): brew install zig llvm python3" >&2
        echo "  Linux: install zig, binutils/llvm, and python3" >&2
        exit 1
    fi
}

ensure_built() {
    local b="$D/build/release/ioniqapp"
    [ "$NO_BUILD" -eq 1 ] && [ -s "$b/SHA256SUMS" ] && return 0
    local need=0
    [ "$REBUILD" -eq 1 ] && need=1
    for req in "$b/bin/ioniqappd" "$b/bin/ioniqtermd" "$b/bin/ioniq-qmlpatch" "$b/bin/collect_logs.sh" "$b/SHA256SUMS"; do
        [ -s "$req" ] || { need=1; break; }
    done
    if [ "$need" -eq 0 ] && [ -d "$D/backend" ]; then
        if [ -n "$(find "$D/backend" "$D/ui" "$D/systemd" "$D/Makefile" -type f -newer "$b/SHA256SUMS" 2>/dev/null | head -n 1)" ]; then
            need=1
        fi
    fi
    [ "$need" -eq 0 ] && return 0
    check_build_tools
    echo "=== Building IONIQ Tools release bundle (takes ~2 seconds, zero car files needed) ==="
    make -C "$D" release
}

while [ $# -gt 0 ]; do
    case "$1" in
        -h|--help)         usage; exit 0 ;;
        --uninstall)       MODE=uninstall; shift ;;
        --collect|--logs)  MODE=collect; shift ;;
        --reboot)          MODE=install-reboot; shift ;;
        --rebuild)         REBUILD=1; shift ;;
        --no-build)        NO_BUILD=1; shift ;;
        -*)                echo "error: unknown option '$1'" >&2; usage >&2; exit 2 ;;
        *)
            if [ -n "$V" ]; then
                echo "error: unexpected argument '$1'" >&2; usage >&2; exit 2
            fi
            V="$1"; shift ;;
    esac
done

if [ -z "$V" ]; then
    case "$MODE" in
        uninstall) pick_usb_stick "UNINSTALL IONIQ Tools" ;;
        collect)   pick_usb_stick "collect privacy-redacted diagnostic logs" ;;
        *)         pick_usb_stick "install/update IONIQ Tools" ;;
    esac
fi

[ -d "$V" ] || { echo "error: not a mounted folder: $V" >&2; exit 1; }
[ -w "$V" ] || { echo "error: USB folder is not writable: $V" >&2; exit 1; }

preserve_carplay_payload() {
    if [ -f "$V/iap2/payload.sh" ]; then
        rm -f "$V/payload.carplay.sh" 2>/dev/null || true
    elif [ -f "$V/payload.sh" ] && ! grep -q 'deploy-ioniqapp' "$V/payload.sh" 2>/dev/null; then
        cp -p "$V/payload.sh" "$V/payload.carplay.sh"
        echo "Preserved legacy CarPlay payload -> $V/payload.carplay.sh (chained automatically)"
    fi
}

clear_ioniqapp_markers() {
    rm -f "$V/deploy-ioniqapp" "$V/deploy-ioniqapp.txt" "$V/deploy-ioniqapp.done" \
          "$V/deploy-ioniqapp-reboot" "$V/deploy-ioniqapp-reboot.txt" "$V/deploy-ioniqapp-reboot.done" \
          "$V/uninstall-ioniqapp" "$V/uninstall-ioniqapp.txt" "$V/uninstall-ioniqapp.done" \
          "$V/collect-ioniqapp" "$V/collect-ioniqapp.txt" "$V/collect-ioniqapp.done" \
          "$V/collect-ioniqapp-keep" "$V/diag-ioniqapp" "$V/diag-ioniqapp.txt" "$V/diag-ioniqapp.done" \
          "$V/IONIQAPP-LOGS-READY.txt" "$V/IONIQAPP-UNINSTALLED.txt"
}

clean_apple_double() {
    dot_clean -m "$1" 2>/dev/null || true
    find "$1" -maxdepth 1 -name '._*' -delete 2>/dev/null || true
}

PAYLOAD_SRC=""
if [ -f "$D/usb/payload.sh" ]; then
    PAYLOAD_SRC="$D/usb/payload.sh"
elif [ -f "$D/deploy/payload.sh" ]; then
    PAYLOAD_SRC="$D/deploy/payload.sh"
fi

if [ "$MODE" = "collect" ]; then
    preserve_carplay_payload
    if [ -n "$PAYLOAD_SRC" ]; then
        COPYFILE_DISABLE=1 cp -X "$PAYLOAD_SRC" "$V/payload.sh" 2>/dev/null || cp "$PAYLOAD_SRC" "$V/payload.sh"
        mkdir -p "$V/ioniqapp"
        COPYFILE_DISABLE=1 cp -X "$PAYLOAD_SRC" "$V/ioniqapp/payload.sh" 2>/dev/null || cp "$PAYLOAD_SRC" "$V/ioniqapp/payload.sh"
        if [ -f "$V/ioniqapp/SHA256SUMS" ] && [ -d "$V/ioniqapp/ui" ] && [ -d "$V/ioniqapp/systemd" ]; then
            ( cd "$V/ioniqapp" && find bin ui systemd payload.sh -type f 2>/dev/null | sort | xargs sh -c 'if command -v shasum >/dev/null 2>&1; then shasum -a 256 "$@"; else sha256sum "$@"; fi' _ > SHA256SUMS )
        fi
    elif [ ! -f "$V/payload.sh" ]; then
        echo "error: no payload.sh on $V and none found in $D" >&2; exit 1
    fi
    mkdir -p "$V/ioniqapp/bin"
    if [ -n "$PAYLOAD_SRC" ]; then
        COPYFILE_DISABLE=1 cp -X "$PAYLOAD_SRC" "$V/ioniqapp/payload.sh" 2>/dev/null || cp "$PAYLOAD_SRC" "$V/ioniqapp/payload.sh"
    fi
    helpers="collect_logs.sh ioniq-popup.sh ioniq-lang.sh"
    for f in "$D"/usb/ioniqapp/bin/lang_*.txt "$D"/backend/lang_*.txt; do
        [ -f "$f" ] && helpers="$helpers ${f##*/}"
    done
    for helper in $helpers; do
        if [ -f "$D/usb/ioniqapp/bin/$helper" ]; then
            cp "$D/usb/ioniqapp/bin/$helper" "$V/ioniqapp/bin/$helper"
        elif [ -f "$D/backend/$helper" ]; then
            cp "$D/backend/$helper" "$V/ioniqapp/bin/$helper"
        fi
    done
    # Regenerate ioniqapp/SHA256SUMS if full bundle exists so future deploy checks stay valid
    if [ -f "$V/ioniqapp/SHA256SUMS" ] && [ -d "$V/ioniqapp/ui" ] && [ -d "$V/ioniqapp/systemd" ]; then
        ( cd "$V/ioniqapp" && find bin ui systemd payload.sh -type f 2>/dev/null | sort | xargs sh -c 'if command -v shasum >/dev/null 2>&1; then shasum -a 256 "$@"; else sha256sum "$@"; fi' _ > SHA256SUMS )
    fi
    clear_ioniqapp_markers
    printf '1\n' > "$V/collect-ioniqapp"
    clean_apple_double "$V"
    sync
    echo ""
    echo "================================================================"
    echo "  USB stick is ready to COLLECT DIAGNOSTIC LOGS ($V)"
    echo "================================================================"
    echo ""
    echo "In your car (parked, car ON — does NOT reboot or change settings):"
    echo "  1. Safely eject this USB stick from your computer."
    echo "  2. Plug the USB stick into the car's front USB data port."
    echo "  3. Wait ~10-15 seconds until 'IONIQ Tools - Logs Ready' pops up on the screen."
    echo "  4. Unplug the USB stick and drag 'ioniqApp-bugreport.txt' into your GitHub Issue:"
    echo "       https://github.com/LocalPaperAI/ioniqApp/issues/new/choose"
    echo ""
    echo "(Wi-Fi passwords, SSH keys, VINs, phone numbers, and unique MACs are automatically redacted.)"
    exit 0
fi

if [ "$MODE" = "uninstall" ]; then
    preserve_carplay_payload
    if [ -n "$PAYLOAD_SRC" ]; then
        COPYFILE_DISABLE=1 cp -X "$PAYLOAD_SRC" "$V/payload.sh" 2>/dev/null || cp "$PAYLOAD_SRC" "$V/payload.sh"
        mkdir -p "$V/ioniqapp"
        COPYFILE_DISABLE=1 cp -X "$PAYLOAD_SRC" "$V/ioniqapp/payload.sh" 2>/dev/null || cp "$PAYLOAD_SRC" "$V/ioniqapp/payload.sh"
        if [ -f "$V/ioniqapp/SHA256SUMS" ] && [ -d "$V/ioniqapp/ui" ] && [ -d "$V/ioniqapp/systemd" ]; then
            ( cd "$V/ioniqapp" && find bin ui systemd payload.sh -type f 2>/dev/null | sort | xargs sh -c 'if command -v shasum >/dev/null 2>&1; then shasum -a 256 "$@"; else sha256sum "$@"; fi' _ > SHA256SUMS )
        fi
    elif [ ! -f "$V/payload.sh" ]; then
        echo "error: no payload.sh on $V and none found in $D" >&2; exit 1
    fi
    clear_ioniqapp_markers
    printf '1\n' > "$V/uninstall-ioniqapp"
    clean_apple_double "$V"
    sync
    echo ""
    echo "================================================================"
    echo "  USB stick is ready to UNINSTALL IONIQ Tools ($V)"
    echo "================================================================"
    echo ""
    echo "In your car (parked, Home screen loaded):"
    echo "  1. Safely eject this USB stick from your computer."
    echo "  2. Plug the USB stick into the car's front USB data port."
    echo "  3. Wait ~5-10 seconds — IONIQ Control & Terminal are removed live (no reboot needed!)"
    echo "     and 'IONIQAPP-UNINSTALLED.txt' is written onto the stick."
    echo "  4. Unplug the USB stick. Your head unit is 100% back to stock UI."
    exit 0
fi

# Install / Live Update mode
BUNDLE_SRC=""
if [ -d "$D/usb/ioniqapp" ] && [ -f "$D/usb/payload.sh" ]; then
    BUNDLE_SRC="$D/usb/ioniqapp"
    PAYLOAD_SRC="$D/usb/payload.sh"
else
    ensure_built
    BUNDLE_SRC="$D/build/release/ioniqapp"
    PAYLOAD_SRC="$D/deploy/payload.sh"
fi

preserve_carplay_payload
clear_ioniqapp_markers
COPYFILE_DISABLE=1 cp -X "$PAYLOAD_SRC" "$V/payload.sh" 2>/dev/null || cp "$PAYLOAD_SRC" "$V/payload.sh"

rm -rf "$V/ioniqapp" "$V/ioniqapp-omp"
COPYFILE_DISABLE=1 cp -RX "$BUNDLE_SRC" "$V/ioniqapp" 2>/dev/null || cp -R "$BUNDLE_SRC" "$V/ioniqapp"
dot_clean -m "$V/ioniqapp" 2>/dev/null || true
find "$V/ioniqapp" -name '._*' -delete 2>/dev/null || true

# Fail explicitly if any 0-byte file exists under ioniqapp/ (kernel 4.1 exFAT fails sha256sum on 0-byte files)
zero_files=$(find "$V/ioniqapp" -type f -size 0)
if [ -n "$zero_files" ]; then
    echo "ERROR: 0-byte files detected in $V/ioniqapp (unsafe for kernel 4.1 exFAT):" >&2
    echo "$zero_files" >&2
    exit 1
fi

( cd "$V/ioniqapp" && sha256_check SHA256SUMS ) || {
    echo "error: file integrity check (ioniqapp/SHA256SUMS) failed on $V" >&2
    exit 1
}

if [ "$MODE" = "install-reboot" ]; then
    printf '1\n' > "$V/deploy-ioniqapp-reboot"
    MARKER_USED="deploy-ioniqapp-reboot"
else
    printf '1\n' > "$V/deploy-ioniqapp"
    MARKER_USED="deploy-ioniqapp"
fi

clean_apple_double "$V"
sync

echo ""
echo "================================================================"
echo "  USB stick is ready!  ($MARKER_USED · SHA256SUMS verified)"
echo "  Location: $V"
echo "================================================================"
echo ""
echo "Next steps in your car (parked, car ON in READY mode):"
echo "  1. Safely eject the USB stick from your computer."
echo "  2. Wait until the car's Home screen finishes loading, then plug in the USB stick."
if [ "$MODE" = "install-reboot" ]; then
    echo "  3. Wait ~10-15 seconds — IONIQ Tools installs and reboots the head unit cleanly."
    echo "  4. Unplug the USB stick while the Hyundai logo restarts."
else
    echo "  3. Wait ~5-10 seconds — IONIQ Tools patches QML on-car, installs, and reloads"
    echo "     the Home screen LIVE with NO reboot ('IONIQ Tools - Installed' popup appears)."
    echo "  4. Unplug the USB stick, swipe to the last Home page, and open 'IONIQ Control' or 'Terminal'!"
fi
echo ""
echo "Good to know:"
echo "  - Need diagnostic logs later? Tap 'Tools & Logs -> Export All to USB' in the app,"
echo "    or simply plug this stick in again ('collect-ioniqapp' is armed automatically after install!)."
echo "  - Want to uninstall? Run './uninstall.sh', or create 'uninstall-ioniqapp.txt' on this stick."
