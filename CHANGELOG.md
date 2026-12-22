# Changelog

All notable changes to **IONIQ Tools (`ioniqApp`)** are documented in this file.

## [Unreleased]

### Added
- **French (`Français`) language:** IONIQ Control UI, touch keyboard, and all backend messages and system pop-ups that already had English and Italian text are now available in French via **Settings → Language** (`LANG=fr` in `/rw_data/ioniqapp/settings.conf`). English remains the default. Backend messages that exist only in Italian are unchanged.

### Changed
- **One file per language:** translations moved out of the code into `ui/lang_<code>.js` (keyed by the English text) and `backend/lang_<code>.txt` (keyed by message name). `make check-i18n`, also run by `make release`, reports missing or unused texts. To add a language, see `ui/I18n.js`.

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
