# How to Grab Logs & Report an Issue (No Terminal · Safe to Share)

**IONIQ Tools (`ioniqApp`)** includes a **1-step, privacy-redacted diagnostic collector** — available both **right on the car screen** and **via USB stick** — so anyone can attach a clean, complete **`ioniqApp-bugreport.txt`** to a GitHub Issue in **10 seconds** without SSH or a computer terminal.

---

## Step 1 — Grab `ioniqApp-bugreport.txt` From Your Car (~10 Seconds, No Reboot)

> [!TIP]
> **Collect logs right after reproducing the issue** (before turning the car off), because live runtime logs in `/tmp` and `/run/ioniqapp` reset when the head unit powers down.

Pick **whichever method is easiest**:

### Option A — Right From the Car Screen *(Fastest if IONIQ Control Opens)*
1. Plug any writable FAT32/exFAT USB stick into your car's front USB data port.
2. Open **IONIQ Control → Tools & Logs → Logs & Export** and tap **Export All to USB**.
3. Wait ~3 seconds for the confirmation toast, then unplug the USB stick!

### Option B — Download `IONIQ-Tools-USB-Collect-Logs.zip` *(Works Even if the UI Didn't Load)*
1. Go to [**Releases (Latest)**](https://github.com/LocalPaperAI/ioniqApp/releases/latest) and download **`IONIQ-Tools-USB-Collect-Logs.zip`**.
2. Unzip it and copy all files inside (`payload.sh`, `ioniqapp/`, and `collect-ioniqapp`) directly onto the **main (top) folder** of your FAT32/exFAT jailbreak USB stick *(if your stick also has `addioCable`, rename its `payload.sh` to `payload.carplay.sh` first)*.
3. With your car **ON** (`READY` mode, parked), plug the USB stick into the front USB data port and wait **10–15 seconds** until **"IONIQ Tools - Logs Ready"** pops up on the car screen (no reboot!).
4. Unplug the USB stick.

### Option C — Use Your Existing `IONIQ Tools` USB Stick *(No Download Needed)*
- **Just installed `IONIQ Tools`?** Your USB stick **already** has `collect-ioniqapp` armed automatically after installation — just plug it in once to dump logs!
- **Collecting logs again later?** Create an empty file named **`collect-ioniqapp.txt`** (or `collect-ioniqapp`) at the top level of your USB stick:
  - **Windows:** Right-click empty space on the USB drive → **New → Text Document** → name it `collect-ioniqapp` *(Windows saves this as `collect-ioniqapp.txt` — both work!)*.
  - **Mac / Linux CLI:** Run `./install.sh --collect` (or `touch /Volumes/<YOUR_USB>/collect-ioniqapp.txt`).
  - *(Bonus: If both `IONIQ Tools` and `addioCable` are chained on the same stick, creating `collect.txt` dumps **both** `ioniqApp-bugreport.txt` and `addioCable-bugreport.txt` in one plug-in!)*

---

## What Files Appear on Your USB Stick?

When you plug the USB stick back into your computer or phone, you will find three new files at the top level of the drive:
- **`IONIQAPP-LOGS-READY.txt`** — confirms the exact timestamp and firmware version captured.
- **`ioniqApp-bugreport.txt`** — **one single self-contained text file** with all system summaries, QML bind-mount checks, Smack audit status, app logs, and DLT extracts — ready to attach to GitHub!
- **`ioniqApp-logs.tar.gz`** — compressed archive of the individual redacted log files.

*(If installation itself was refused during preflight, attach **`IONIQAPP-INSTALL.log`** from the USB stick as well.)*

---

## What Privacy & Security Info Is Automatically Removed?

Before writing `ioniqApp-bugreport.txt` and `ioniqApp-logs.tar.gz` to your USB stick, `collect_logs.sh` runs an on-car scrubber that **automatically excludes and redacts private data**:

| Item | How it is protected |
|---|---|
| **Saved Wi-Fi passwords (`wifi_saved.tsv`, `wpa.conf`) & CarPlay PSKs (`ap.psk`, `aa.env`)** | Never copied; any occurrence in logs, as text or as hex, is replaced with `<PSK-REDACTED>` |
| **SSH public keys (`authorized_keys`)** | Never copied; key blobs in logs are replaced with `<SSH-KEY-REDACTED>` |
| **Phone, router & car Bluetooth / Wi-Fi MAC addresses** | Middle bytes masked (`AA:BB:CC:xx:xx:FF`) — preserves vendor OUI for debugging without exposing unique hardware IDs |
| **Raw message dumps (hex) in the bridge and shim logs** | Only the length and message number are kept; the contents (Wi-Fi password, phone name, song titles) become `<HEX-REDACTED>` |
| **Names of Wi-Fi networks you connect to** | Replaced with `<SSID-REDACTED>`; saved networks are only counted |
| **17-character Vehicle Identification Numbers (VINs)** | Replaced with `<VIN-REDACTED>` |
| **Caller / dialled phone numbers** | Replaced with `<PHONE-REDACTED>` |

> [!NOTE]
> Because **`ioniqApp-bugreport.txt`** is a plain text file, you can double-click it in **Notepad** (Windows), **TextEdit** (Mac), or **Files** (iPhone/Android) to inspect every line yourself before uploading!

---

## Step 2 — Open a GitHub Issue & Attach Your Report

1. Open [**New GitHub Issue**](https://github.com/LocalPaperAI/ioniqApp/issues/new/choose).
2. Click **Get started** next to **Bug Report** (or **New Car / Firmware Compatibility** if preflight refused a new software version).
3. Fill in the short dropdowns (feature affected, car model, software version, `SINON`/`ERIS`).
4. **Drag and drop `ioniqApp-bugreport.txt`** (and `ioniqApp-logs.tar.gz` or screen photos if helpful) straight from your USB stick into the **Logs** box — wait 2 seconds until `[ioniqApp-bugreport.txt](https://github.com/...)` appears, then click **Submit new issue**!
