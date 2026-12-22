#!/usr/bin/env bash
# deploy_vm.sh - Push & run IONIQ Tools live on the behomelab Gen5W VM test bench.
# Patches stock QML directly inside the guest using static ioniq-qmlpatch (zero host rootfs needed).
# Usage:
#   ./deploy/deploy_vm.sh [--mock|--real] [behomelab@192.168.68.100]
set -euo pipefail

D=$(cd "$(dirname "$0")/.." && pwd)
MOCK=1
if [ "${1:-}" = "--real" ]; then
    MOCK=0
    shift
elif [ "${1:-}" = "--mock" ]; then
    MOCK=1
    shift
fi
HOST=${1:-behomelab@192.168.68.100}

make -C "$D" release

echo "Staging IONIQ Tools release bundle to $HOST:/tmp/ioniqapp-vm..."
ssh -o BatchMode=yes "$HOST" 'rm -rf /tmp/ioniqapp-vm && mkdir -p /tmp/ioniqapp-vm'
scp -rq "$D/build/release/ioniqapp" "$HOST:/tmp/ioniqapp-vm/"

echo "Deploying into running Gen5W VM, patching stock QML on-guest, and starting..."
ssh -o BatchMode=yes "$HOST" "MOCK=$MOCK bash -s" <<'EOF'
set -euo pipefail
cd ~/ioniq5-gen5w_l-vm

tools/guest.sh '[ -x /rw_data/ioniqapp/bin/ioniqapp-boot.sh ] && /bin/sh /rw_data/ioniqapp/bin/ioniqapp-boot.sh stop 2>/dev/null || true; mkdir -p /rw_data/ioniqapp/bin /rw_data/ioniqapp/ui /rw_data/ioniqapp/qml /rw_data/ioniqapp/systemd'
tools/push.sh /rw_data/ioniqapp/bin /tmp/ioniqapp-vm/ioniqapp/bin/*
tools/push.sh /rw_data/ioniqapp/ui /tmp/ioniqapp-vm/ioniqapp/ui/*
tools/push.sh /rw_data/ioniqapp/systemd /tmp/ioniqapp-vm/ioniqapp/systemd/*

if [ "$MOCK" = "1" ]; then
    tools/guest.sh 'printf "1\n" > /rw_data/ioniqapp/mock'
else
    tools/guest.sh 'rm -f /rw_data/ioniqapp/mock'
fi

tools/guest.sh 'chmod 755 /rw_data/ioniqapp/bin/* && rm -rf /rw_data/ioniqapp/qml/* && printf "0\n" > /rw_data/ioniqapp/boot_attempts && /bin/sh /rw_data/ioniqapp/bin/ioniqapp-boot.sh start && pkill -x AppHomeScreen 2>/dev/null || true'
sleep 4
tools/guest.sh 'cat /tmp/ioniqapp-boot.log; echo "--- health ---"; busybox wget -qO- http://127.0.0.1:8787/health 2>/dev/null || true'
EOF
