#!/usr/bin/env bash
# uninstall.sh - Prepare a USB stick to completely uninstall IONIQ Tools (live rollback, no reboot).
#
# Usage:
#   ./uninstall.sh                 (auto-detects your USB stick and asks before writing)
#   ./uninstall.sh /path/to/USB    (prepares a specific USB stick)
set -euo pipefail

D=$(cd "$(dirname "$0")" && pwd)

if [ $# -ge 1 ]; then
    case "$1" in
        -h|--help)
            echo "Usage: ./uninstall.sh [/path/to/USB]"
            echo ""
            echo "Prepares your USB stick to completely remove IONIQ Tools (live, no reboot)."
            echo "No computer terminal? Create a file named 'uninstall-ioniqapp.txt' on your USB stick"
            echo "and plug it into the car."
            exit 0
            ;;
    esac
    exec "$D/install.sh" --uninstall "$1"
fi

exec "$D/install.sh" --uninstall
