# Changelog

All notable changes to **IONIQ Tools (`ioniqApp`)** are documented in this file.

## [v2.7.3] — 2026-12-23

### Added
- **In-App `Classic` / `Ultra` CarPlay Climate Style Toggle (`ui/IoniqControlApp.qml`, `backend/ioniqappd.c`, `backend/ioniqapp-ctl.sh`, `backend/collect_logs.sh`, `ui/lang_*.js`, `backend/lang_*.txt`, suggested by `@Th0masDB` in `addioCable#40`):**
  - Added a dedicated **CarPlay Climate Style** (`Classic` | `Ultra`) selector directly below **CarPlay Climate & Car Page** (`POST /api/carplay/ultra-style`, visible whenever CarPlay Climate is set to `View`, `Temp`, or `Full`), eliminating the need for USB `vs-ultra` / `vs-classic` marker files:
    - **`Classic`** *(default)* — Bottom climate bar + Car Page telemetry; works immediately on existing CarPlay pairings with zero re-pairing required.
    - **`Ultra`** — Dedicated standalone **`Climate`** and **`Vehicle`** apps in the CarPlay app grid (notes the one-time iPhone *Forget This Car* re-pair on first activation, backed by `addioCable v1.2.10+`'s automatic rapid-teardown circuit breaker).
  - Live switching updates `/rw_data/om/iap2/vs_ultra` / `vs_classic`, stages or clears `/run/iap2bt/cpaac.ultra`, refreshes `/run/iap2bt/cpaac.vspi`, and restarts `iap2vs` via `iap2_bridge.sh vs-start`, with complete 5-language localization (**English**, **Deutsch**, **Français**, **Italiano**, **Svenska**).

## [v2.7.2] — 2026-12-23

### Fixed & Improved
- **3-Option & 4-Option ISLA / Speed Limit Support via Native `AppSetup` QML USM Bridge (`backend/ioniq-sli.sh`, `systemd/ioniqapp-boot.sh`):**
  - Some Gen5W_L vehicles expose **4 Speed Limit options** (`ISLA_OptUsm2Sta`: *Speed limit assist* · *Speed limit warning* · *Speed limit information* · *Off*), while pre-ISA2 / 3-mode vehicles expose **3 Speed Limit options** (`ISLA_OptUsmSta`: *Speed limit assist* · *Speed limit warning* · *Off* — where *Speed limit information* does not exist, causing `vrSetISLA(0)` and `mute_2s_press` to no-op).
  - Stages a read-only `tmpfs` QML bridge on `AppSetup`'s singleton `Q_Appsetting_TopBar_New.qml` before `ApplicationLauncher` starts (`oem` / `can4ae` modes; zero `/` writes, zero Smack denials, unmounted cleanly when set to `Off` or stopped) that inspects live `modelUsm.listModelUsmDriveAssistSpeedLimit` inside `AppSetup`:
    - **4-option EU ISA cars:** selects `Speed limit information` (`usmSpeedLimit = 2`) once CAN feedback arrives, keeping the speed-limit sign on the cluster/HUD while muting warning chimes.
    - **3-option ISLA cars:** automatically falls back to `Off` (`usmSpeedLimit = 3`; opt-out via `/rw_data/ioniqapp/sli_3mode_skip`), dispatching the vehicle's native `AppSetup` CAN TX (`0x04AE` on 3DHigh, `0x006B` on 2D/3DLow).
    - Stops immediately upon cluster CAN RX confirmation (bounded to at most 3 retries, zero bus spam, never overrides manual mid-drive changes) and also handles live **Test** / **Star button → SLI** triggers.
  - Corrected the direct M-CAN fallback frames in `ioniq-sli.sh` (`0x00C2` zero-fill `[00 00 00 00 00 04 00 00]` matching `AppSetup` 3DHigh `0x545cc0`, and `0x04AE` `[00 02 08 20 00 00 00 01]` for 3-mode *Off*).

## [v2.7.1] — 2026-12-23

### Added
- **Swedish (`Svenska`, `sv`) Language Support (`ui/lang_sv.js`, `backend/lang_sv.txt`, `ui/I18n.js`, `ui/IoniqControlApp.qml`, `backend/ioniq-evpanel.sh`, PR #12 by @Gust3n):**
  - Complete Swedish localization across all 6 **IONIQ Control** tabs, the **Live EV Split-Screen Dashboard**, the **Touch Keyboard**, backend responses, and native head-unit pop-ups (`375` UI strings and `103` backend messages across 5 languages verified by `make check-i18n`).
  - Updated the **Settings** language selector layout so all five languages (**Italiano**, **English**, **Français**, **Deutsch**, **Svenska**) fit on screen without scrolling.

## [v2.7.0] — 2026-12-23

### Added
- **Live EV Power & Efficiency Split-Screen Dashboard (`ui/IoniqSplitPanel.qml`, `backend/ioniq-evpanel.sh`, `backend/ioniq-qmlpatch.c`, `patch/patch_qml.py`, `systemd/ioniqapp-boot.sh`, `backend/ioniqapp-ctl.sh`, `backend/ioniqappd.c`, `ui/IoniqControlApp.qml`, researched by Hurty / `ioniq5-mods`):**
  - Upgrades the stock right-hand Split Screen **Electricity Use** widget (`/app/plugins/ElectricityUseWidget/qml/{main_AW.qml,QHMI_PHEVWidget_ScreenMain_AW.qml}` and `/app/share/AssistantWindow/qml/components/{QHMI_RingList.qml,QHMI_RingList4G.qml}`) across all Split-Screen host apps (`AppHomeScreen`, `AppNavi`, `AppProjection`, `AppMedia`, `AppEURadio`) using fail-closed SHA-256 verification and read-only `tmpfs` bind-mounts (`ioniq-qmlpatch --split`, zero `/` writes).
  - **Interactive Power & Per-km Efficiency Graphs:** Tap the top chart to toggle between live **Power now / Charging** (`kW` drawn vs. regenerated/charging, 60 × 5 s 5-minute bar graph) and **Consumption** (`kWh/100 km`, `km/kWh`, `Wh/km`, or `mi/kWh`, 30-km per-km bar graph with average line); tap the unit pill or period pill (`This drive` / `Last drive`, `Since charge`, `Last N km`) to cycle.
  - **6 Customizable Live Telemetry Tiles (15 Metrics):** Tap any of the 6 tiles to cycle through Charge (`%`), Range (`km`), Period efficiency, Battery temperature (`°C`), Outside temperature (`°C`), Climate (`kW`), Energy left (`kWh`), Climate-off range gain (`+km`), Trip distance (`km`), Trip energy (`kWh`), Regen braking (`kWh`), Electronics (`kW`), Time left / Fast charge to target (`min`), Range at target (`km`), and 12V battery (`%`), with layout and unit choices persisted across apps and reboots in `/rw_data/ioniqapp/panel.conf`.
  - **Zero-Crash Local File Dropbox & Multi-Platform CAN Decoder (`backend/ioniq-evpanel.sh`):** Communicates via `file:///tmp/ioniq_panel/line` and `Canvas.save()` triggers (`chmod 777` + Smack `*`) instead of HTTP `XMLHttpRequest` (avoiding `AppNavi`'s `libssl` conflict), sleeps at 0% CPU on a FIFO when the widget is off-screen, and decodes 11-bit CAN frames (`IONIQ 5`, `EV6`, `Niro`, `Kona`), 29-bit CAN-FD sub-frames (`IONIQ 6`), and `2D` cluster frames (`Hyundai Inster`) from `/log_data/dltlog` with live `/run/iap2bt/ev-soc` fallback.
  - **1-Tap Toggle & 4-Language Localization:** Added **Split-Screen EV Dashboard** toggle (`POST /api/evpanel/{enable,disable}`) under **IONIQ Control → Vehicle & Controls**, with complete **English**, **Italiano**, **Français**, and **Deutsch** translations (`375` UI strings and `103` backend messages verified by `make check-i18n`) across both **IONIQ Control** and the Split-Screen Dashboard itself.

## [v2.6.5] — 2026-12-23

### Added & Improved
- **German (`Deutsch`, `de`) Language Support (`ui/lang_de.js`, `backend/lang_de.txt`, `ui/I18n.js`, `ui/IoniqControlApp.qml`, `backend/ioniqapp-ctl.sh`):**
  - Complete German localization across all 6 **IONIQ Control** tabs, the **Touch Keyboard**, backend responses, and native head-unit toast pop-ups (`332` UI strings and `101` backend messages verified by `make check-i18n`).
  - Updated the **Settings** language selector layout so all four languages (**Italiano**, **English**, **Français**, **Deutsch**) are visible on screen simultaneously without scrolling.
  - Synchronizes the selected language code to `/rw_data/om/iap2/lang.conf` when `addioCable` is installed so CarPlay's **Vehicle / Car Page** and **Notices** localize automatically on the next session.
- **Documentation Refresh (`README.md`):**
  - Updated feature overview and API reference for German (`de`), 4-mode EU Speed Limit Info (`Off` | `OEM` | `Mute 2s` | `CAN`), and 1-tap CarPlay Display Corners (`Rounded` | `Square`).

## [v2.6.4] — 2026-12-23

### Fixed & Improved
- **EU Speed Limit Information / ISLA Sound Mute on `260820` & IONIQ 6 (`backend/ioniq-sli.sh`, `backend/ioniqapp-ctl.sh`, `ui/IoniqControlApp.qml`, Issue #9):**
  - Primes `AppSetup`'s `m_usmSupportMap` (`0xd88`), `usmSpeedLimit` (`0x2e0`), and `usmDASpeedLimitWarningSound` (`0x202`) via read-only `SetUSMInitialRequest` before applying D-Bus or M-CAN actions so ISLA muting works reliably even when *Settings → Vehicle* has not been opened yet.
  - **`OEM` mode:** Now emits both idempotent OEM signals (`vrSetISLA(int32:0)` for 4-mode `usmSpeedLimit → SLI` and `vrSetISLA(int32:3)` for `260820+` `usmDASpeedLimitWarningSound → OFF`) on `AppVH`'s canonical `/com/lge/avn/appmanager/info` path.
  - **New `Mute 2s` mode (`mute2s`):** Emits a single-shot OEM `/Information com.lge.avn.appmanager.info.mute_2s_press` signal per ignition cycle (`AppSetup::onMuteLongPress()`, the `260820` 2-second steering-wheel Mute handler) without a `+14 s` repeat that could toggle sound back on.
  - **Vehicle-aware `CAN` mode (`can4ae`):** Auto-detects the vehicle USM family across `/app/share/version/*`, `/etc/version.txt`, `VBTConfig.json`, and AP SSID — pulsing `0x00C2` (`3DHigh` USM, `[FF FF FF FF FF 04 FF FF] → [00..00]`) on **IONIQ 6 (`CE_E`)**, `0x0013` (`3DLow`/`2D` USM, `[00 00 00 00 00 20 00 00] → [00..00]`) on **IONIQ 5 / Inster / Kona (`NE_E` / `AX_E`)**, and `0x04AE` on **Kia / ISLA2** units.
- **IONIQ Control Stays Open During Background CarPlay/AA Transitions & Safe Classic Climate Default (`backend/ioniq-qmlpatch.c`, `patch/patch_qml.py`, `systemd/ioniqapp-boot.sh`, `backend/ioniqapp-ctl.sh`, Issue #10):**
  - Fixed `onRequestUpdatePageIndexChanged` in `QHMI_HomeScreenMain_Advanced.qml` (`QMLPATCH_VER=3`, auto-regenerated on boot) so background `Phone Projection ↔ Apple CarPlay / Android Auto` tile updates and `AppProjection` foreground/teardown bounces no longer close **IONIQ Control** or **IONIQ Terminal**, while genuine physical `HOME` button presses still close the overlay cleanly.
  - Changed **CarPlay Climate & Car Page** (`View` | `Temp` | `Full`) to default to rock-solid Classic `vehicleStateProtocol` (zero *Forget This Car* required, zero `altScreen`/`uiSync` teardown loops on existing pairings unless `/rw_data/om/iap2/vs_ultra` explicitly opts into the experimental Ultra cluster theme).
  - Updated **CarPlay Display Corners → `Square`** (`cmd_carplay_corners`) to write `masks=1` without forcing `viewarea=1`, preserving side-dock and bottom-dock sizing cleanly.
- **Fast Boot Fallback Only Announces `AppNavi` (`backend/ioniq-fastboot.sh`, PR #11 by @arvkmr):**
  - When the Home screen paints before `AppNavi` starts, Fast Boot now sends `com.lge.avn.applauncher.inform.launched` only for `AppNavi` (`30`) instead of spoofing `launched` for running `$LATER` apps, preventing `ApplicationManager` on `260128` EV6 first boots from restarting `$LATER` apps and `AppProjection`.
- **Hardened Diagnostic Log Redaction (`backend/collect_logs.sh`):**
  - Extended `redact_stream` to mask 12-hex contiguous MACs/Device IDs (`bt_mac=...`, `0x...`), ASCII-hex MACs inside `bplist-hex:` dumps (preserving valid `bplist00` byte lengths), space-separated hex-byte MACs in `wpa_supplicant` P2P dumps, WPS `uuid=`, and USB `SerialNumber=`.

## [v2.6.3] — 2026-12-23

### Added
- **1-Tap CarPlay Display Corners Toggle (`backend/ioniqapp-ctl.sh`, `backend/ioniqappd.c`, `ui/IoniqControlApp.qml`):**
  - Added **CarPlay Display Corners** (`Rounded` | `Square`, `POST /api/carplay/corners`) in **IONIQ Control → CarPlay & SSH** to toggle `addioCable v1.2.1+`'s edge-to-edge square corner clipping (`cornerMasks = true` + full-display view area in `/rw_data/om/iap2/corners.conf` and `/run/iap2bt/cpaac.corners`) and eliminate the four black corner triangles on rectangular 12.3" panels. Takes effect on the next CarPlay connection with zero reboot.
  - Full English, Français, and Italiano translations (`330` UI strings, `100` backend messages verified by `make check-i18n`).

## [v2.6.2] — 2026-12-23

### Improved & Fixed
- **Full CarPlay Ultra Handshake Integration (`backend/ioniqapp-ctl.sh`, `backend/lang_*.txt`):**
  - Updated `POST /api/carplay/ultra` (`Off` | `View` | `Temp` | `Full`) for `addioCable v1.2.2+`'s full CarPlay Ultra theme (`Climate` & `Vehicle` apps + `Settings -> Themes`), staging `/run/iap2bt/cpaac.ultra` (unless `/rw_data/om/iap2/vs_classic` opts into Classic Dock-Only mode), delegating dynamic `cpaac.vspi` generation to `iap2_bridge.sh vs-start` (`iap2vs describe`) instead of overwriting it with the static fallback plist, keeping `/tmp/CANService` intact in `View` mode for read-only initial DATC/USM CAN state queries, and cleanly stripping `,vehicleStateProtocol`, `,altScreen`, and `,uiSync` when turned `Off`.
  - Updated English, Français, and Italiano status messages to remind first-time CarPlay Ultra users to *Forget This Car* once in iPhone `Settings -> General -> CarPlay` and reconnect with mobile data enabled so iOS downloads the CarPlay Ultra theme.
- **CarPlay Ultra Diagnostics (`backend/collect_logs.sh`):**
  - Added `/run/iap2bt/iap2vs.log` (privacy-redacted tail), `iap2vs` process inspection, and `/rw_data/om/iap2/{vs_listen,vs_classic,vs_cmd,vs_seats,vs_kept,dock.conf}` summary to `ioniqApp-bugreport.txt` and `ioniqApp-logs.tar.gz`.

## [v2.6.1] — 2026-12-23

### Added
- **1-Tap CarPlay Dock Position Toggle (`backend/ioniqapp-ctl.sh`, `backend/ioniqappd.c`, `ui/IoniqControlApp.qml`):**
  - Added **CarPlay Dock Position** (`Auto` | `Bottom` | `Side`, `POST /api/carplay/dock`) in **IONIQ Control → CarPlay & SSH** to switch live between automatic dock placement (`Auto` — side dock normally, bottom dock when CarPlay Climate is enabled), pinned **Bottom** dock (`dock.conf=1` + `/run/iap2bt/cpaac.dock`), and pinned classic **Side** dock (`dock.conf=stock`, overriding bottom dock even when CarPlay Climate / Car Page is active). Takes effect on the next CarPlay connection with zero reboot.
  - Full English, Français, and Italiano translations (`324` UI strings, `97` backend messages verified by `make check-i18n`).

## [v2.6.0] — 2026-12-23

### Added
- **Zero-Flash Cold-Boot Disclaimer Hide + Lightweight Boot Progress Bar ("fastconfirm v11" — `backend/ioniq-qmlpatch.c`, `patch/patch_qml.py`, `backend/ioniq-fastboot.sh`, `systemd/ioniqapp-boot.sh`, researched by Hurty / `ioniq5-mods`):**
  - Upgrades `Screen_AppStandbyClock_Confirm_Profile.qml` across all 3 Gen5W_L theme families (`qml_eco3.0`, `qml_new2.0` / `new_qml`, `qml_genesis`, auto-regenerated on upgrade via `QMLPATCH_VER=2`) using safe `tmpfs` bind-mounts (zero `/` writes):
    1. **Preloaded-frame hide (`isComingAppID === 0` & `10`):** Raises `idStandbyBackground.z = 1000` and sets `root.enabled = !omHide` during both cold-boot preload (`isComingAppID === 0`, ~12–37 s after power-on) and the confirm transition (`isComingAppID === 10`), eliminating the 0.6–1 s Confirm flash and blocking phantom touches on disabled buttons.
    2. **Zero-animation boot progress overlay ("Starting up" → "Ready"):** Displays a non-animated module status row (`Home · Media · Radio · Bluetooth · Settings · Navigation`) and 5%-stepped progress bar fed once per second from `/tmp/om_bootstat` (`ioniq-fastboot.sh bootstat`), avoiding Qt animation CPU overhead during startup.
    3. **Single-press Confirm + safety fallbacks:** Fires `KEY_EVT_CONFIRMSCREEN_BUTTON_CONFIRM_CLICKED` once when `appIDFromAppMainFront === 10 && enableBtn`, keeps the screen masked until `appIDFromAppMainFront !== 10`, re-arms cleanly on warm ACC cycles, and falls back to the stock screen on active calls, system popups (`currentPopupID > 0`), secondary-driver lockout, or after ~12 s.
- **Optional "Fast Boot (Navigation later)" Toggle (`backend/ioniq-fastboot.sh`, `backend/ioniq-qmlpatch.c`, `backend/ioniqappd.c`, `ui/IoniqControlApp.qml`, researched by Hurty / `ioniq5-mods`):**
  - Reaches the interactive Home screen ~10–18 s sooner on cold start (opt-in toggle under **IONIQ Control → CarPlay & SSH / Boot**, `POST /api/fastboot/{enable,disable}`): temporarily bind-mounts over `/navi/Bin/AppNavi.sign` in RAM so `AppLauncher` does not block `preloadcomplete` on the 144 MB OEM `AppNavi` binary, boosts `AppHomeScreen` scheduling priority (`-10`) while deferring background daemons (`18`) until Home paints 3 frames (`2px` `Canvas` → `GET /api/homeup?n=3`), restores all priorities to `0`, releases the RAM bind-mounts, and launches `AppNavi` quietly in the background 2 s later.
- **1-Tap CarPlay Climate & Car Page ("CarPlay Ultra-Lite") Selector & Live CarPlay Notices (`backend/ioniqapp-ctl.sh`, `backend/ioniqappd.c`, `backend/ioniq-precond.sh`, `backend/ioniq-starkey.sh`, `ui/IoniqControlApp.qml`):**
  - Added **CarPlay Climate & Car Page** (`Off` | `View` | `Temp` | `Full`, `POST /api/carplay/ultra`) in **IONIQ Control → CarPlay & SSH** to configure `addioCable v1.2.0+`'s CarPlay bottom climate bar, Car Page telemetry/controls, and Car Volume sliders (`/rw_data/om/iap2/{vs_listen,vs_cmd}`) with live `iap2vs` management.
  - Physical `★` button triggers for **Battery Pre-conditioning** and **SLI / ISLA** now also push non-blocking native CarPlay banner notices to `/run/iap2bt/vs.notice` when CarPlay Ultra-Lite is active.
  - Full English, Français, and Italiano translations (`316` UI strings, `93` backend messages verified by `make check-i18n`).

## [v2.5.0] — 2026-12-23

### Added
- **1-Tap EV Routing Battery & Charging Plug Selector (`backend/ioniqapp-ctl.sh`, `backend/ioniqappd.c`, `ui/IoniqControlApp.qml`):**
  - Added **EV Routing Battery (kWh)** (`Auto` | `42` | `49` | `53` | `58` | `64` | `72.6` | `77.4` | `84` | `Off`) and **EV Charging Plugs** (`Auto (CCS2)` | `CCS1` | `NACS` | `CHAdeMO`) controls in **IONIQ Control → CarPlay & SSH** (`POST /api/carplay/ev`).
  - Automatically writes `/rw_data/om/iap2/extra.conf` (preserving any custom user options), refreshes `/rw_data/om/b/iap2bt.conf`, toggles Android Auto EV routing (`/rw_data/om/iap2/no_aa_ev` / `/run/iap2bt/aa.no_ev`) when set to `Off`, and hot-reloads `iap2bt` live without rebooting whenever no active CarPlay `:7000` session is mid-stream.
- **Expanded Console `★` & Independent Steering-Wheel `★` Button Mapper (`backend/ioniq-starkey.sh`, `backend/ioniqapp-ctl.sh`, `backend/ioniqappd.c`, `ui/IoniqControlApp.qml`):**
  - Added independent **Steering-Wheel Star (`★`) Button** mapping (`com.lge.car.micom.can` `NotifyKeySWRCEvent` `0x02 0x01`, `POST /api/starkey/wheel`) alongside the **Console Star (`★`) Button** (`NotifyKeyFrontPannelEvent` `0x17 0x01`, `POST /api/starkey/mode`) inside a single zero-polling `dbus-monitor` watcher.
  - Expanded available physical `★` actions on both buttons to: **`Off`**, **`App`** (open IONIQ Control), **`CarPlay / AA`** (screen-only OEM foreground transition without interrupting audio), **`Pre-cond.`** (toggle manual battery pre-conditioning + native pop-up), **`SLI / ISLA`** (send Speed Limit Info pulse + native confirmation pop-up), and **`Script`** (execute `/rw_data/ioniqapp/star.sh` or `star.sh` from a mounted USB stick with native `RESULT:` pop-up).
  - Full English, Français, and Italiano UI & pop-up translations (`300` UI strings, `85` backend messages verified by `make check-i18n`).

## [v2.4.4] — 2026-12-22

### Fixed
- **CarPlay & Android Auto Shortcuts Switching Audio to DAB Radio (`#7` — reported by `@laserranger3000`, `backend/ioniqapp-ctl.sh`, `backend/collect_logs.sh`):**
  - `reason=97` (`eUSER_INPUT_TOUCH_MEDIAGATE_CARPLAY`) and `reason=98` (`eUSER_INPUT_TOUCH_MEDIAGATE_ANDROIDAUTO`) introduced in `v2.4.2` belong to `AppHomeScreen`'s MediaGate source selector (`0x78c486`), which instructs `AppProjection` (`CCarPlayCtrl::showWindowFG` `[FG] MEDIA/MODE/AVON/LAST`) and `ApplicationManager` to invoke `handleEventModes(0xc)` and switch the head unit's AV source to `HUAVMode` (`APP_DAB [192]` when Wireless CarPlay audio was acquired via AirPlay rather than wired iAP2).
  - Restored `AppHomeScreen`'s exact OEM Home Screen icon transitions (`int32:304 int32:110 int32:41 int32:1 int32:0` for Apple CarPlay at `0x7ebb8d`, and `int32:304 int32:111 int32:42 int32:1 int32:0` for Android Auto at `0x7eb86a`), which take `CCarPlayCtrl::showWindowFG`'s screen-only `UI_BASE` path (`handleEventModes(0xd)` + `RequestUI("")`, paired with `addioCable v1.1.6+`'s `RequestUI` screen-take promotion) without invoking MediaGate AV-source switching.
  - Added `PRJA` / `AMGR` / `AUDM` / `UISH` DLT context and `cpaac-run.log` to `collect_logs.sh` for full audio-transition visibility.

## [v2.4.3] — 2026-12-22

### Improved
- **Diagnostic Log Privacy Redaction (`backend/collect_logs.sh` — reported by `@Adrixop95` in `addioCable#2`):**
  - Extended `redact_stream` (`--redact-stdin`) to mask BlueZ/`vbtd` D-Bus object-path MACs (`/dev_XX_XX_XX_XX_XX_XX`), hyphenated MACs (`XX-XX-XX-XX-XX-XX`), and 6-byte decimal MAC arrays (`[d0, d1, d2, xx, xx, d5]`), and to redact navigation street names, destinations, maneuver/lane descriptions, and CAN-TP UTF-16LE street frames (`0x6E7` / `0x49B`) across collected logs and DLT extracts.

## [v2.4.2] — 2026-12-22

### Fixed
- **CarPlay & Android Auto Shortcuts Preserving Media Playback (`#7` — reported by `@laserranger3000`, `backend/ioniqapp-ctl.sh`):**
  - Updated `cmd_carplay_front` for Apple CarPlay (`110`) to send `reason=97` (`0x61 = eUSER_INPUT_TOUCH_MEDIAGATE_CARPLAY`, matching `AppHomeScreen`'s OEM Apple CarPlay tile) instead of `reason=41`. `AppProjection` now immediately emits `notify_resume` (eliminating the 10-second `ResponseHandler::rollbackTransition`) and retains CarPlay audio channel `[76]` instead of falling through `UpdateAvModeResponse` → `takeMainAudioByHUAVMode()` → `APP_DAB [77]` and stopping CarPlay playback.
  - Fixed Android Auto foreground target from `appid=109` (`APP_IPOD2_AUDIO`) to `appid=111` (`APP_ANDROIDAUTO`) with OEM Home Screen `reason=98` (`0x62 = eUSER_INPUT_TOUCH_MEDIAGATE_ANDROIDAUTO`).
- **USB Installer & UI Reboot Black-Screen Hang (`#8` — reported by `@laserranger3000`, `deploy/payload.sh`, `backend/ioniqapp-ctl.sh`):**
  - Synchronous `/sbin/reboot` (`systemctl reboot`) inside `payload.sh` deadlocked `systemd`'s `umount.target` (`JobTimeoutSec=30min`) because `SINON` (`usbautomount`) blocks waiting for `payload.sh` to exit while `ApplicationManager` is already terminated (`SIGTERM`), leaving the screen black until a pinhole reset.
  - `reboot_hu()` now detaches `/tmp/.iq-reboot.sh` (`cd /tmp`, closed FDs) and exits `payload.sh` immediately (`exit 0`), then lazy-unmounts `$usb_root`, runs `systemctl --no-block reboot`, and enforces `/bin/systemctl --force reboot || /sbin/reboot -f` after 3 seconds. Added the same `--force` fallback to UI-triggered `cmd_system_reboot`.
- **Diagnostic Log Clarity (`backend/collect_logs.sh`):**
  - Included packet counters (`ip -s -details link show can0/can1/can2`) and `/proc/net/can/stats` so Gen5W_L's micom SPI `can0` (`state DOWN` while actively receiving 50k+ CAN frames) is clearly visible in bug reports.

## [v2.4.1] — 2026-12-22

### Fixed
- **Top Status Bar & `★` CarPlay / Android Auto Shortcut (`#5` — reported by `@laserranger3000`, `backend/ioniqapp-ctl.sh`):**
  - Fixed leading-whitespace matching on `dbus-send` `int32 1` output (`cp= int32 1`) so active CarPlay sessions (`110`) are reliably recognized and brought to the foreground instead of popping `"Projection not connected"`.
  - Fixed the `ApplicationManager` Android Auto status D-Bus method name (`ask_android_auto_play_enable_status`), enabling active Wireless/Wired Android Auto sessions (`109`) to foreground cleanly too.
- **Safety Disclaimer Auto-Confirm Disarm on Cold Boot (`#6` — reported by `@laserranger3000`, `backend/ioniq-qmlpatch.c`, `patch/patch_qml.py`):**
  - Stock `/app/bin/AppStandbyClock` initializes `m_currentPopupID` and `m_appIDFromAppMainFront` to `-1` (`0xFFFFFFFF`), not `0`. Updated the popup and foreground guards from `!== 0` to `> 0` so auto-confirm no longer disarms itself with `"popup"` at `150 ms` on cold boot while still disarming immediately whenever a genuine system popup (`ID > 0`) or manual profile change occurs.
- **AIO `deploy-all` Install Reboot Delay (`#5`, `deploy/payload.sh`):**
  - Removed the premature `$usb_root/collect` marker write during a successful `IONIQ-AIO-USB-Install.zip` (`deploy-all`) handoff so `addioCable` proceeds directly to `deploy-all` + head-unit reboot instead of pausing ~60 s for a full log export while `AppHomeScreen` is stopped.

## [v2.4.0] — 2026-12-22

### Added
- **French (`Français`) language & 1-file-per-language `i18n` catalog (`@kelyaenn`, PR #4):**
  - IONIQ Control UI, touch keyboard, backend messages, and native system pop-ups are now available in **English** (default), **Français**, and **Italiano** via **Settings → Language** (`LANG=fr` in `/rw_data/ioniqapp/settings.conf`).
  - Translations live in `ui/lang_<code>.js` (keyed by English text) and `backend/lang_<code>.txt` (keyed by message ID), checked at build time by `make check-i18n` (`scripts/check_i18n.py`).

### Fixed
- **AIO `deploy-all` continuation on QML refusal (`deploy/payload.sh`):** When `ioniq-qmlpatch` refuses an unrecognized or externally modified QML tree during a combined `IONIQ-AIO-USB-Install.zip` (`deploy-all`) run, `payload.sh` now arms `collect` / `collect-ioniqapp` and hands off cleanly to `addioCable` (`chain_next`) instead of aborting before `addioCable` deploys.

## [v2.3.0] — 2026-12-22

### Added
- **Hyundai, Kia & Genesis Multi-Theme Support (`#3` — reported by `@skinkie`):** Automatically patches and stages all present Gen5W_L QML theme trees (`qml_eco3.0` for `-gui:3` Hyundai EVs, `qml_new2.0` / `new_qml` for `-gui:1` Kia Niro/Sportage/EV6/Ceed/Sorento & Hyundai `new2.0`, and `qml_genesis` for `-gui:2` Genesis), adapts Status Bar icons for Kia's always-dark bar, and expands the Home grid when the last page has `< 2` free slots.
- **Event-Driven EU Speed Limit Information (`SLI`) on Ignition (`#1` — requested by `@prat89`):** Added `ioniq-sli.sh` and UI controls (`Off` | `OEM` | `CAN 4AE` + `Test` in **Vehicle & Controls**) firing once per ignition cycle on `ApplicationManager` `ign_status` (`0 → 1`) signals with zero 15-second CAN polling loops and zero `/` writes.
- **English default UI (`#2` — `@thewillwilson`):** Changed default UI language from Italian to English on fresh installs.

## [v2.2.1] — 2026-12-22

### Fixed
- **Dirty-stick upgrade safety (`deploy/payload.sh`):** Prefer fresh `iap2/payload.sh` (and clean up any leftover legacy `payload.carplay.sh`) before falling back to `payload.carplay.sh`, so upgrading an unformatted USB stick from an older manual dual-install to `IONIQ-AIO-USB-Install.zip` always executes the new `addioCable` payload.

## [v2.2.0] — 2026-12-22

### Added
- **Zero-Rename Bidirectional Coexistence & All-in-One (`IONIQ-AIO-USB-*.zip`) Support (`deploy/payload.sh`, `Makefile`, `scripts/make-release.sh`, `install.sh`):**
  - Bundled self-contained `ioniqapp/payload.sh` (verified inside `ioniqapp/SHA256SUMS`), added loop-free bidirectional chaining (`IONIQAIO_NO_CHAIN` / `IONIQAIO_FROM_IQ` -> `iap2/payload.sh` or `payload.carplay.sh`), and omitted root `SHA256SUMS` from `IONIQ-Tools-USB-Install.zip` so users can unzip `addioCable` and `IONIQ Tools` onto the same USB stick in **either order** (clicking *Replace* on `payload.sh`, zero file renaming needed) or use the single `IONIQ-AIO-USB-Install.zip` bundle.
  - Added single-reboot combined `deploy-all` / `deploy + deploy-ioniqapp` orchestration (suppressing premature Home reload and `"Unplug USB stick"` popups while `addioCable` finishes copying `iap2/`), single-popup combined `collect` (`COLLECT_NO_POPUP=1` handoff), and `uninstall-all` support.
- **Wireless Projection Mode (`Both` / `CarPlay` / `Android Auto`) Sync with `addioCable v1.1.8+` (`backend/ioniqapp-ctl.sh`, `backend/ioniqappd.c`, `ui/IoniqControlApp.qml`):**
  - Added touch-friendly **Modalità Wireless / Wireless Mode** (`Entrambi / Both`, `CarPlay`, `Android Auto`) selector in `IONIQ Control` (`POST /api/carplay/mode` -> `/rw_data/om/iap2/mode.conf` & `/run/iap2bt/mode`).
  - Updated top-bar projection shortcut (`cmd_carplay_front`) to foreground active Wireless Android Auto (`109`) as well as Wireless CarPlay (`110`), and synced per-model AP SSID resolution (`IONIQ5/6`, `Inster`, `EV6`, `i30`, `Elantra`, `Hyundai-CarPlay`).

## [v2.1.0] — 2026-12-22

### Added
- **Zero-Proprietary-Input Packaging & Ready-to-Use USB Zips (`scripts/make-release.sh`, `.github/workflows/release.yml`):**
  - Added static Silvermont C on-car QML patcher (`backend/ioniq-qmlpatch.c`) with built-in FIPS 180-4 SHA-256 and exact anchor verification so release bundles and GitHub Actions builds require **zero firmware files** and work across compatible Gen5W_L `eco3.0` releases (`260128`, `260820`, etc.).
  - Publishes 3 ready-to-unzip USB stick packages on GitHub Releases: **`IONIQ-Tools-USB-Install.zip`**, **`IONIQ-Tools-USB-Collect-Logs.zip`**, and **`IONIQ-Tools-USB-Uninstall.zip`** + `SHA256SUMS.txt`.
  - Added guided top-level `./install.sh` (`--collect`, `--uninstall`, `--reboot`, `--rebuild`, automatic USB detection & `addioCable` `payload.carplay.sh` chaining) and `./uninstall.sh`, plus case-insensitive Windows `.txt` USB marker support.
- **1-Step Privacy-Redacted Bug Reporting (`backend/collect_logs.sh`, `docs/REPORTING-ISSUES.md`, `.github/ISSUE_TEMPLATE/`):**
  - Generates **`ioniqApp-bugreport.txt`**, **`ioniqApp-logs.tar.gz`**, and **`IONIQAPP-LOGS-READY.txt`** (with native on-screen popup) via either **Tools & Logs → Export All to USB**, `IONIQ-Tools-USB-Collect-Logs.zip`, or `collect-ioniqapp.txt` (and chains with `addioCable` when `collect.txt` is used on a shared stick).
  - Automatically redacts saved Wi-Fi passwords (`wifi_saved.tsv`), `wpa_supplicant` & CarPlay PSKs, SSH keys, VINs, phone numbers, and middle MAC bytes (`AA:BB:CC:xx:xx:FF`).
  - Added structured GitHub Issue Forms (`bug_report.yml`, `firmware_or_feature.yml`, `config.yml`) and step-by-step guides (`docs/REPORTING-ISSUES.md`, `docs/INSTALL.md`).
- **Custom Boot Logo & Splash Animation (`backend/ioniq-bootlogo.sh`):**
  - Switch between all 8 built-in Hyundai/N/Genesis/Kia firmware `.mp4` animations or import a custom USB `.mp4` (`< 50 MB`, `ftyp` header validated, staged on `tmpfs` and bind-mounted read-only before `ApplicationLauncher`).

## [v2.0.0] — 2026-12-21

### Added
- Manual Battery Pre-conditioning (`0x4ED` / `0x0C7`), `AppDMClient` offline OTA Update Blocker (preserving Bluelink & SOS), Top Status Bar Quick-Action Icons (CarPlay & Pre-conditioning), Physical `★` Button Remap, Bluelink Remote Climate Auto-Heated Front Seats (`0x4A2`), Native Hyundai System Pop-ups, In-App Log Viewer + USB Export, DLT CAN Bus Logger with Markers, and Root USB Script Runner.
- Native OOTB `eco3.0` UI (`1920×720`, Day/Night themes, `HKMC_FONT_R`/`HKMC_FONT_B`, IT/EN bilingual), Wireless CarPlay zero-reboot toggle, Dropbear SSH `:2222`, Wi-Fi Manager, Auto-Confirm Safety Disclaimer, and standalone PTY `Terminal`.
