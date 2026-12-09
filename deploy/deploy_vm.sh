#!/usr/bin/env bash
# deploy_vm.sh - Push & run IONIQ Control live on the behomelab Gen5W VM test bench.
# Usage:
#   ./deploy/deploy_vm.sh [--mock] [behomelab@192.168.68.100]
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

if [ ! -x "$D/build/ioniqappd" ] || [ ! -f "$D/build/icon_ioniq_control.png" ]; then
    make -C "$D" daemon icon
fi

echo "Staging IONIQ Control files to $HOST:/tmp/ioniqapp-vm..."
ssh -o BatchMode=yes "$HOST" 'rm -rf /tmp/ioniqapp-vm && mkdir -p /tmp/ioniqapp-vm/bin /tmp/ioniqapp-vm/ui /tmp/ioniqapp-vm/patch'
scp -q "$D/build/ioniqappd" "$D/backend/ioniqapp-ctl.sh" "$D/systemd/ioniqapp-boot.sh" "$HOST:/tmp/ioniqapp-vm/bin/"
scp -q "$D/ui/IoniqControlApp.qml" "$D/ui/TouchKeyboard.qml" "$D/build/icon_ioniq_control.png" "$HOST:/tmp/ioniqapp-vm/ui/"
scp -q "$D/patch/patch_qml.py" "$HOST:/tmp/ioniqapp-vm/patch/"

echo "Pulling VM's own stock QML, patching, pushing into guest, and starting..."
ssh -o BatchMode=yes "$HOST" "MOCK=$MOCK bash -s" <<'EOF'
set -euo pipefail
cd ~/ioniq5-gen5w_l-vm

# Pull the VM's stock QML (unmount first if previously bound)
tools/guest.sh 'umount -l /app/share/AppHomeScreen/qml_eco3.0/HomeScreen/QHMI_HomeScreenMain_Advanced.qml 2>/dev/null || true; umount -l /app/share/AppHomeScreen/qml_eco3.0/component/QMenuPageNoDrag.qml 2>/dev/null || true'

rm -rf /tmp/ioniqapp-vm/stock_qml /tmp/ioniqapp-vm/qml
mkdir -p /tmp/ioniqapp-vm/stock_qml/component /tmp/ioniqapp-vm/stock_qml/HomeScreen
tools/pull.sh /app/share/AppHomeScreen/qml_eco3.0/component/QMenuPageNoDrag.qml /tmp/ioniqapp-vm/stock_qml/component/
tools/pull.sh /app/share/AppHomeScreen/qml_eco3.0/HomeScreen/QHMI_HomeScreenMain_Advanced.qml /tmp/ioniqapp-vm/stock_qml/HomeScreen/

python3 /tmp/ioniqapp-vm/patch/patch_qml.py /tmp/ioniqapp-vm/stock_qml /tmp/ioniqapp-vm/qml

# Push into running VM under /rw_data/ioniqapp (push.sh assigns floor label '_')
tools/guest.sh 'mkdir -p /rw_data/ioniqapp/bin /rw_data/ioniqapp/ui /rw_data/ioniqapp/qml'
tools/push.sh /rw_data/ioniqapp/bin /tmp/ioniqapp-vm/bin/ioniqappd /tmp/ioniqapp-vm/bin/ioniqapp-ctl.sh /tmp/ioniqapp-vm/bin/ioniqapp-boot.sh
tools/push.sh /rw_data/ioniqapp/ui /tmp/ioniqapp-vm/ui/IoniqControlApp.qml /tmp/ioniqapp-vm/ui/TouchKeyboard.qml /tmp/ioniqapp-vm/ui/icon_ioniq_control.png
tools/push.sh /rw_data/ioniqapp/qml /tmp/ioniqapp-vm/qml/QMenuPageNoDrag.qml /tmp/ioniqapp-vm/qml/QHMI_HomeScreenMain_Advanced.qml /tmp/ioniqapp-vm/qml/qml_stock.sha256

if [ "$MOCK" = "1" ]; then
    tools/guest.sh ': > /rw_data/ioniqapp/mock'
else
    tools/guest.sh 'rm -f /rw_data/ioniqapp/mock'
fi

tools/guest.sh '/bin/sh /rw_data/ioniqapp/bin/ioniqapp-boot.sh restart && pkill -x AppHomeScreen 2>/dev/null || true'
sleep 4
tools/guest.sh 'cat /tmp/ioniqapp-boot.log; echo "--- health ---"; busybox wget -qO- http://127.0.0.1:8787/health 2>/dev/null || true'
EOF
