# Step-by-Step Install, Update & Uninstall Guide

This guide walks you through installing, updating, or removing **IONIQ Tools (`ioniqApp` — IONIQ Control & Terminal)** on a rooted **Hyundai, Kia, or Genesis Linux Gen5W_L (`1920×720`)** head unit (`260128`, `260820`, etc. — supports `qml_eco3.0`, `qml_new2.0` / `new_qml`, and `qml_genesis`).

> [!IMPORTANT]
> **Safety first:** Always plug in the USB stick while **parked** with the car in **READY** mode. `IONIQ Tools` never writes to factory `/app` binaries or firmware QML files — it patches QML into `/rw_data/ioniqapp/qml` on-car and bind-mounts over `tmpfs`.

---

## 1. Easy Install (Ready-to-Use USB Zip — No Building or Terminal Needed)

Works on **Windows, macOS, Linux, Chromebook, Android, and iPhone/iPad**.

### Step A — Copy Onto Your Jailbreak USB Stick
1. Go to [**GitHub Releases (Latest)**](https://github.com/LocalPaperAI/ioniqApp/releases/latest) and download **`IONIQ-Tools-USB-Install.zip`**.
2. **Coexisting with `addioCable` (Wireless CarPlay / Android Auto)?**
   - With `addioCable v1.1.9+` and `IONIQ Tools v2.2.0+`, you can unzip **both** packages onto the same USB stick root in **either order** — just click **Replace** when asked about `payload.sh` (no renaming needed!).
3. Unzip `IONIQ-Tools-USB-Install.zip` and copy **all files inside** directly onto the **top (root) folder** of your FAT32/exFAT USB stick:
   ```text
   USB Stick (e.g. E:\ or /Volumes/IONIQ6)
   ├── payload.sh
   ├── deploy-ioniqapp
   ├── SHA256SUMS
   ├── ioniqapp/
   └── (optional) payload.carplay.sh
   ```
4. Safely **eject** the USB stick.

### Step B — Plug Into Your Car (~5–10 Seconds, Zero Reboot!)
1. Start your car (**READY** mode, parked) and wait until the Home screen finishes loading.
2. Plug the USB stick into the **front USB data port**.
3. Wait **5–10 seconds**:
   - First, `payload.sh` verifies `SHA256SUMS` and runs **`ioniq-qmlpatch`** against your car's genuine stock QML files. If your firmware layout doesn't match, it stops immediately without changing a single file and explains why in `IONIQAPP-INSTALL.log`.
   - If compatible, it installs `/rw_data/ioniqapp`, reloads the Home screen & Status Bar **live with NO reboot**, and shows a native popup: **"IONIQ Tools - Installed"**.
4. **Unplug the USB stick**, swipe to the last Home screen page, and tap **IONIQ Control** or **Terminal**!

---

## 2. Guided CLI Install / Build From Source (macOS / Linux)

Zero proprietary car firmware files are needed to build from source either:

```sh
git clone https://github.com/LocalPaperAI/ioniqApp.git
cd ioniqApp
./install.sh
```
*(Auto-detects your USB stick, preserves any existing `addioCable` `payload.sh` → `payload.carplay.sh`, builds if needed using `zig` + `llvm`/`binutils` + `python3`, and verifies `SHA256SUMS` on the stick.)*

Live update over SSH (~3 seconds, no USB stick needed):
```sh
make update-ssh HOST=sinon@192.168.68.150
```

---

## 3. How to Uninstall (100% Back to Factory, Live, Zero Reboot)

Pick whichever method is easiest:

- **Option A — 1-Step Uninstall Zip:** Download **`IONIQ-Tools-USB-Uninstall.zip`** from [**Releases**](https://github.com/LocalPaperAI/ioniqApp/releases/latest), unzip onto the top folder of your USB stick, and plug it into the car for ~5 seconds (`IONIQAPP-UNINSTALLED.txt` confirms removal).
- **Option B — Empty `uninstall-ioniqapp.txt` file:** Create an empty file named **`uninstall-ioniqapp.txt`** (or `uninstall-ioniqapp`) on your existing `IONIQ Tools` USB stick and plug it into the car.
- **Option C — CLI or SSH:** Run `./uninstall.sh` (USB) or `./deploy/install_ssh.sh --uninstall sinon@192.168.68.150` (SSH).

---

## 4. Collecting Diagnostic Logs & Reporting Bugs

See [**docs/REPORTING-ISSUES.md**](REPORTING-ISSUES.md) for the 10-second privacy-redacted **`ioniqApp-bugreport.txt`** workflow (via in-app **Export All to USB**, **`IONIQ-Tools-USB-Collect-Logs.zip`**, or `collect-ioniqapp.txt`).
