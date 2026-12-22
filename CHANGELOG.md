# Changelog

All notable changes to **IONIQ Tools (`ioniqApp`)** are documented in this file.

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
