# Technical Architecture & Gen5W_L Platform Notes

This document captures the platform constraints, firmware internals, and hard-won real-car findings that shaped `ioniqApp` on Hyundai Gen5W_L (`CE_E.EUR.S5W_L.001.001.260128`, kernel `4.1.27`, glibc `2.25`, Qt `5.4`, Broadcom `BCM4359`/`bcmdhd`, enforcing Smack `UNECE=1`).

---

## 1. Why QML Bind-Mounts Must Be Staged on `tmpfs`

`/rw_data` is mounted from an encrypted device-mapper volume (`/dev/mapper/rw_data_enc`). Under the stock systemd configuration, the synthetic device unit `dev-mapper-rw_data_enc.device` remains `inactive (dead)` after boot.

When a runtime `mount --bind /rw_data/... /app/share/...` is executed directly from `/rw_data`, systemd parses `/proc/self/mountinfo`, creates a transient `.mount` unit with `BindsTo=dev-mapper-rw_data_enc.device`, sees the `.device` unit is dead, and **immediately unmounts the bind-mount within milliseconds**.

**Solution (`systemd/ioniqapp-boot.sh`):**
1. Patch & verify each present Gen5W_L QML theme tree (`eco3.0` for `-gui:3` Hyundai EVs, `new2.0` / `new_qml` for `-gui:1` Kia & Hyundai `new2.0`, `genesis` for `-gui:2` Genesis) against `/rw_data/ioniqapp/qml/<theme>/qml_stock.sha256` (fail-closed).
2. Copy the patched QML onto `tmpfs` at `/run/ioniqapp/qml/<theme>/` (fallback `/tmp/ioniqapp-qml/<theme>/`).
3. Apply Smack floor label `_` (`chsmack -a '_'`).
4. Bind-mount read-only from `tmpfs` onto `/app/share/...`. Because `What=tmpfs` carries no `.device` dependency, mounts persist for the entire boot session across Hyundai, Kia, and Genesis UIs.

---

## 2. Enforcing Smack (`UNECE=1`) Design

- `AppHomeScreen` executes under `SMACK64EXEC = App::home`; `AppStandbyClock` executes under `SMACK64EXEC = App::standbyclock`.
- Every directory and file read by HMI apps (`/rw_data/ioniqapp/{ui,qml,bin}`, `/run/ioniqapp/qml/*`) is explicitly labeled with Smack floor `_` individually (never relying on multi-path fallback to `*`).
- Loopback TCP (`127.0.0.1`) carries no CIPSO label, allowing `XMLHttpRequest` from `App::home` to talk directly to `ioniqappd` (`:8787`) and `ioniqtermd` (`:8788`) with **zero Smack audit denials**.
- `ioniqapp.service` sets `KillMode=none` so stopping/restarting the service never kills Dropbear SSH, client `wpa_supplicant`, or `iap2_bridge.sh` spawned into the same cgroup.

---

## 3. Auto-Confirm Safety Disclaimer (`AppStandbyClock`)

### Boot Flow
`ApplicationManager` gates foreground UI via `is_standby_agree_pressed` until `AppStandbyClock` receives `HMIEVENTS.KEY_EVT_CONFIRMSCREEN_BUTTON_CONFIRM_CLICKED`, runs `confirmSkPressed()`, activates the driver profile (`UserProfileManager` → language, theme, Digital Key sync), emits D-Bus `NotifyConfirmStatus(false)`, and invokes `gotoHomeScreen()`.

### Guarded QML Patch (`patch/patch_qml.py`)
- Only `Screen_AppStandbyClock_Confirm_Profile.qml` and `Screen_AppStandbyClock_Confirm.qml` are patched, and **only** bind-mounted when `/rw_data/ioniqapp/skip_confirm` exists.
- `Screen_AppStandbyClock_ValetMode.qml` and `firstSetup/Profile_FirstRun_*.qml` are completely untouched.
- **Anti-race delay**: waits `~750 ms` (`ticks >= 5`) so `AppStandbyClockEngine::inter_show_window_fg()` finishes `DRAW FINISHED >>> Return Plane 1` cleanly before emitting the Confirm event.
- **Zero flash + fail-safe**: hides the popup containers (`opacity: 0.0`) while auto-confirm runs, with a `5.5 s` fallback timer guaranteeing visibility if anything blocks confirmation.
- **Safety guards**:
  - Immediately disarms and reveals UI at `0 ms` if `isCalling`, `isSysPopupOn`, `currentPopupID !== 0`, or manual profile switch (`crtDriver !== firstDriverID`) is detected.
  - Stops retry polling on `onConfirmIsStartChanged` (e.g., PIN password prompt or Bluelink sync popup).
  - Resets `ioniqShowFallbackUi = true` and `ioniqArmed = false` on leaving foreground (`appIDFromAppMainFront !== 10`), and only re-arms on genuine `accStatus === false` or `isPowerOff === true` transitions — preventing both warm-ACC blank screens and manual **Change User** hijacks.

---

## 4. Real-Car Wi-Fi (`bcmdhd`), BusyBox & Dropbear Gotchas

- **Zero-reboot CarPlay ↔ Wi-Fi switching**: Stopping live CarPlay stops `apkeeper`, `bootrun`, `chanmon`, `dltkeeper`, `sniff`, `iap2bt`, `dhcpd`, and AP `wpa_supplicant` without unloading `libcpaac.so`. Because `bcmdhd` leaves a stale `type AP` interface state after AP termination, `ioniqapp-ctl.sh` checks live AP PIDs rather than `iw` mode and forces `ip link set wlan0 down && iw dev wlan0 set type managed && ip link set wlan0 up`.
- **BusyBox 1.23 `awk` `SIGABRT` bug**: The stock `/usr/bin/awk -> /bin/busybox` crashes with `free(): invalid pointer` on `getline < var` when `var` is passed via `-v`. Saved SSIDs are instead streamed inline via stdin (`__IQ_SAVED__\t<ssid>`) and matched via `ENVIRON["IQ_MATCH"]` (zero `getline`, zero `-v` backslash corruption).
- **Special characters in SSID/PSK**: `wpa_supplicant v2.5` does not unescape `\"` or `\\` inside quoted strings. `cmd_wifi_connect` encodes SSIDs as hex (`ssid=<hex>`) and pre-hashes passphrases with `wpa_passphrase`.
- **DHCP**: Stock firmware ships no `udhcpc`/`dhclient`; `payload.sh` seeds static BusyBox `1.36.1` (`sinon-busybox`) to `/rw_data/ioniqapp/bin/busybox` and invokes `udhcpc -s /rw_data/ioniqapp/bin/udhcpc.script` (preserving IPv6 `fe80::` link-local and setting `brd +`).
- **Dropbear SSH**: Requires a `sinon:` entry in both `/tmp/passwd` and `/tmp/shadow` (`sinon:!:19000:0:99999:7:::`) for key authentication to succeed.
- **Kernel 4.1 exFAT `sha256sum`**: Returns I/O error on 0-byte files. All USB markers (`deploy-ioniqapp`, `uninstall-ioniqapp`, `diag-ioniqapp`) and staged files are strictly non-empty, enforced by `deploy/make_usb.sh`.
- **Socket FD hygiene**: Both C daemons mark sockets `FD_CLOEXEC` and close all FDs `>= 3` in forked children so backgrounded daemons (`wpa_supplicant`, `dropbear`, `iap2_bridge`, `bash`) never inherit open HTTP sockets or listening ports.
