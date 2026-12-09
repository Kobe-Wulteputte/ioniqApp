# AGENTS.md — Gen5W Infotainment VM Test Bench

Use the remote QEMU/KVM test bench on `behomelab` to build, deploy, and visually test UI/QML changes and companion services safely in an emulated Hyundai Gen5W (1920x720) head unit before testing on physical hardware.

## Preferred Interface: `gen5w-vm` MCP Server (Fastest!)
A global Antigravity MCP server (`gen5w-vm`, registered in `~/.gemini/config/mcp_config.json`) wraps the test bench over a persistent SSH ControlMaster + RAM `/dev/shm` QMP helper (~160 ms screenshots returned **directly inline**, zero `scp`/`read_file` loops):

### Lifecycle, Health & Logs
- **`vm_power(action="start"|"stop"|"restart", profile="car", fresh=false, unece=1, navi=true, mods="", wait_ready=true, screenshot=false)`** — Start, stop, or restart QEMU + VNC (`5900`) + `panel.py` (`8765`) cleanly (auto-fixes non-root socket permissions on every start).
- **`vm_status(include_guest=true)`** — VM/panel/MCU health, socket status, running guest processes, and recent `lsm=SMACK` denials in one call.
- **`vm_logs(source="smack"|"dmesg"|"systemd"|"dlt"|"mcu"|"serial"|"boothealth"|"vm", grep="", unit="", tail=60)`** — Unified filtered log viewer (host logs like `mcu`/`serial`/`vm` work even when the VM is stopped).

### Screen, Touch & Automation
- **`vm_screenshot(grid=true, grid_step=100, crop=[x,y,w,h], format="jpeg"|"png")`** — Live 1920x720 screenshot returned inline. Use `grid=true` to overlay an X/Y pixel ruler so taps hit exact button coordinates on the first try; use `crop` to zoom into small widgets.
- **`vm_tap(x, y, wait_ms=800, screenshot=true, grid=false)`** — Tap + wait + inline screenshot in one call.
- **`vm_swipe(x1, y1, x2, y2, duration_ms=350, wait_ms=800, screenshot=true)`** — Swipe + wait + inline screenshot in one call.
- **`vm_hwkey(name="home"|"map"|"nav"|"radio"|"media"|"setup"|"seek_prev"|"seek_next", long=false, screenshot=true)`** — Press physical faceplate key + inline screenshot.
- **`vm_sequence(steps=[...])`** — Run an entire multi-step UI/test sequence (`tap`, `swipe`, `hwkey`, `wait`, `shot`, `exec`) over a **single QMP connection** and receive all labeled screenshots inline.

### Guest Shell, Files, MCU, CAN & Snapshots
- **`vm_push(local_paths=[...], guest_dir="/rw_data/...", post_exec="...")`** — Push Mac files straight into the running VM (auto-applies Smack floor label `_`) and optionally run a guest command (e.g. reload/bind-mount) in one call.
- **`vm_pull(guest_paths=[...], local_dir="..." | inline_text=true)`** — Pull files or inspect guest logs/configs inline.
- **`vm_exec(command="...")`** — Run commands in the Smack `Privileged` guest shell (auto-blocks unsafe `cat /dev/kmsg` and `LayerManagerControl get scene`).
- **`vm_mcu(action="ignition_on"|"ignition_off"|"reset"|"state"|"stats"|"placeholders"|"raw")`** — Control/query the emulated MCU.
- **`vm_can(action="signals"|"set"|"send"|"dump"|"ids", ...)`** — Simulate or inspect virtual CAN traffic.
- **`vm_checkpoint(action="save"|"load"|"list"|"delete", tag="...")`** — Instant QEMU state snapshots/rollbacks before risky tests.

### Offline Rootfs, Theme & ELF Binary Analysis (works even when VM is stopped!)
- **`rootfs_find(pattern="*", subpath="", tree="rootfs"|"new_gui", file_type=""|"f"|"d"|"l")`** — Fast file/symlink search across the extracted firmware rootfs or `new_gui/` theme assets.
- **`rootfs_grep(query="...", subpath="", glob="*.qml", tree="rootfs"|"new_gui", ignore_case=false, context_lines=0)`** — Fast regex/literal search across QML, JS, systemd units, scripts, and configs.
- **`rootfs_read(path="/app/share/...", start_line=1, end_line=250, tree="rootfs"|"new_gui")`** — Read firmware text files with line numbers, **SHA-256 hash**, permissions, symlink target, and **Smack label** from `/etc/smack-relabel-ro.sh`.
- **`rootfs_binary_info(path="/app/bin/...", symbol_filter="", strings_grep="", min_str_len=5)`** — Inspect any ELF binary or `.so`: `file`, SHA-256, Smack label, `NEEDED`/`SONAME`/`RPATH`, filtered dynamic symbols, and filtered strings.

*(Use these MCP tools whenever available; fall back to direct SSH commands below only if the MCP server isn't loaded in the current session.)*

## Environment (Direct SSH Reference)
- **Host:** `ssh -o BatchMode=yes behomelab@192.168.68.100` (SSH key auth is configured from this MacBook).
- **VM repository on server:** `~/ioniq5-gen5w_l-vm`
- **Firmware & profile:** EU Gen5W wide (1920x720), `PROFILE=car` (`car_type=55`, `CAN_TYPE=3`, `optUNECE=1`, `lcd_type=4`), with full UI theme resources mounted at `/navi/system/system/new_gui` (no navigation maps).
- **Live viewer on MacBook (for the user):** `/Users/ianne/.gemini/antigravity/scratch/ioniq5-gen5w_l-vm/vm_display.sh` (native SDL3 Metal VNC viewer + hardware key bar).

## Checking & Starting the VM (on `behomelab`)
Check if QEMU and the control panel are running:
```bash
ssh -o BatchMode=yes behomelab@192.168.68.100 'pgrep -af "qemu-system-x86_64|panel.py"'
```

If not running, start them headless with VNC (`127.0.0.1:5900`) and `panel.py` (`127.0.0.1:8765`):
```bash
cd ~/ioniq5-gen5w_l-vm
sudo setsid bash -c "HEADLESS=1 VNC=127.0.0.1:0 PROFILE=car ./start.sh > run/vm-bench.log 2>&1" </dev/null >/dev/null 2>&1 &
sudo setsid python3 tools/panel.py > run/panel.log 2>&1 </dev/null &
```

## Testing & Automation Commands (run in `~/ioniq5-gen5w_l-vm` on `behomelab`)
All runtime sockets and `run/dev.img` are owned by `behomelab`, so all commands below run **without `sudo`** over non-interactive SSH:
- **Observer shell inside the head unit** (Smack `Privileged` label):
  - `tools/guest.sh '<command>'` (e.g. `ps -ef`, `dmesg`, `systemctl --failed`, check `/log_data/audit/audit.log` for `lsm=SMACK`).
- **Copy files in/out of the running VM** (pushed files automatically receive Smack floor label `_`):
  - `tools/push.sh <dir-in-unit> <file-or-dir>...`
  - `tools/pull.sh <path-in-unit>... <host-dir>`
- **Test QML / UI overlays cleanly:**
  - Persistent bind-mounted mods live in `custom/<name>/mod.py` (see `custom/README.md`) and are enabled with `MODS="<name>"` or reloaded live via `tools/modlive.sh`.
  - For quick iteration, push modified QML files via `tools/push.sh /tmp/...`, bind-mount them inside `tools/guest.sh`, and restart the target app to verify rendering and touch input.
- **Visual verification (1920x720 PNG screenshot):**
  - `python3 tools/shot.py /tmp/screen.png` (then `scp behomelab@192.168.68.100:/tmp/screen.png /tmp/screen.png` to inspect locally).
- **Touchscreen & hardware buttons:**
  - `python3 tools/touch.py tap X Y`
  - `python3 tools/touch.py swipe X1 Y1 X2 Y2`
  - `tools/hwkey.sh home` (also: `map`, `nav`, `radio`, `media`, `setup`, `seek_prev`, `seek_next`).
- **MCU / Ignition / CAN bus simulation:**
  - `tools/mcuctl.sh send 8340 2f` (ignition ON), `tools/mcuctl.sh send 8340 00` (ignition OFF), `tools/mcuctl.sh reset`, `tools/mcuctl.sh stats`.
  - `tools/can.sh send <id-hex> <data-hex>`, `tools/can.sh dump 5`, `tools/car.py signals`, `tools/car.py set <signal>=<value>`.
- **Fast snapshots before risky changes:**
  - `tools/checkpoint.sh save <tag>` and `tools/checkpoint.sh load <tag>`.
- **Diagnostics:**
  - `tools/boothealth.py`, `tools/collect.sh`, `tools/whatdid.py -- <command>`.

## Important Notes & Guardrails
- **Do not** run `cat /dev/kmsg` (never returns; use `dmesg`) or `LayerManagerControl get scene` (crashes Weston and triggers a unit reset) inside `tools/guest.sh`.
- Enforcing Smack (`UNECE=1`) is enabled; check `/log_data/audit/audit.log` (`grep lsm=SMACK`) if files or processes cannot communicate as expected.
- Review `docs/DIFFERENCES.md` in `~/ioniq5-gen5w_l-vm` for hardware differences (software OpenGL via Mesa `llvmpipe`, no physical Wi-Fi radio, no physical CarPlay hardware, no `AppNavi` maps).
