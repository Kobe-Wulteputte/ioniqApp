# Add-ons

An add-on is a separate app with its own tile on the Home screen, next to IONIQ Control and Terminal. It lives in its own folder and its own project, so features for one car do not have to be part of IONIQ Tools.

## Folder

`/rw_data/ioniqapp/addons/<id>/`, without subfolders:

| File | |
|---|---|
| `addon.conf` | `NAME=` tile text, `PAGE=` QML file, `ICON=` 99x99 PNG. `<id>` and file names: letters, digits, `.`, `_`, `-` |
| the QML page | 1920x720, QtQuick 2.4. Emit `closeRequested()` to go back to Home |
| `run.sh` | Optional. Called as root with `start` at boot and `stop` before an update or uninstall |
| `SHA256SUMS` | Checked when installing from USB |

Up to four add-ons, in alphabetical order. The tiles take the next free places on the last Home page, or a new page if there is no room; Hyundai's Home screen has at most three pages, so on a completely full menu a tile can be missing. A folder that is not right is skipped (see `/tmp/ioniqapp-boot.log`).

The page runs inside Hyundai's Home app: a page that hangs also hangs Home. Do slow work in a program started by `run.sh` and read the results over `http://127.0.0.1:<port>`. Ports 8787 and 8788 are taken.

## Install, update and remove

Put the folder in `ioniqapp/addons/` on an IONIQ Tools install stick and install as usual. To remove one, delete its folder in the Terminal app and restart the head unit. Uninstalling IONIQ Tools removes all add-ons.
