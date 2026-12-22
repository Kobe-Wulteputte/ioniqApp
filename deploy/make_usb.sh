#!/usr/bin/env bash
# make_usb.sh - Compatibility wrapper around top-level ./install.sh.
# Usage:
#   ./deploy/make_usb.sh [/Volumes/<STICK>]
#   ./deploy/make_usb.sh --collect [/Volumes/<STICK>]
#   ./deploy/make_usb.sh --reboot [/Volumes/<STICK>]
#   ./deploy/make_usb.sh --uninstall [/Volumes/<STICK>]
set -euo pipefail

D=$(cd "$(dirname "$0")/.." && pwd)
exec "$D/install.sh" "$@"
