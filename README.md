# IONIQ Control (`ioniqApp`)

App nativa nella griglia Home della **Hyundai IONIQ 6 (Gen5W_L `260128`)** per controllare direttamente dallo schermo `1920×720`:

- **CarPlay Wireless ON / OFF** — abilita/disabilita l'autostart di `om-iap2-boot.service` (`ioniq6-carplay`) + avvio/arresto immediato dell'AP CarPlay + pulsante **Riavvia Unità**.
- **SSH (Dropbear :2222) ON / OFF** — avvia/ferma `dropbearmulti` con configurazione automatica del firewall e comando `ssh -p 2222 sinon@<ip>` sempre visibile.
- **Dettagli Wi-Fi live** — modalità (`CarPlay AP` vs `Client Wi-Fi`), SSID, IPv4, Gateway, IPv6 link-local, banda e canale (`2.4 / 5 GHz`), segnale dBm + tacche, sicurezza, stato WPA, MAC/BSSID e traffico RX/TX.
- **Scan e connessione ad altre reti Wi-Fi** — scansione delle reti vicine, elenco reti salvate, connessione ad hotspot/Wi-Fi di casa con **tastiera touch on-screen** (`QWERTY` + maiuscole + simboli) e aggiunta manuale SSID.

## Sicurezza & Reversibilità
- **Nessun file di sistema modificato** su `/` (soltanto bind-mount dei due file QML `QMenuPageNoDrag.qml` e `QHMI_HomeScreenMain_Advanced.qml` al boot, con controllo SHA-256 fail-closed).
- Il backend `ioniqappd` (binario C statico musl) ascolta **solo su `127.0.0.1:8787`** (mai esposto su Wi-Fi) e non esegue mai interpolazione shell di SSID/password.
- 100% compatibile con **Smack enforcing (`UNECE=1`)** e disinstallabile con un solo comando o chiavetta USB.

## Build (su macOS)
Richiede `zig` e `python3`, oltre al dump `~/dev/ioniq6/hu-rootfs` (oppure `ROOTFS=/path/to/hu-rootfs`):

```sh
make release
```

## Test sulla VM Gen5W live (`behomelab`)
```sh
./deploy/deploy_vm.sh --mock
```
*(Richiede accesso senza password ai tool VM su `behomelab`, es. `NOPASSWD` sudo per `~/ioniq5-gen5w_l-vm/tools/`.)*

## Installazione sull'auto reale

### Via SSH (consigliato quando collegato al Wi-Fi di casa o AP)
```sh
./deploy/install_ssh.sh sinon@192.168.68.150
```
Disinstallazione via SSH:
```sh
./deploy/install_ssh.sh --uninstall sinon@192.168.68.150
```

### Via chiavetta USB (offline, SINON)
```sh
./deploy/make_usb.sh /Volumes/<STICK>
```
Inserisci la chiavetta in auto a quadro acceso: verifica `SHA256SUMS` e gli hash QML di sistema, installa `/rw_data/ioniqapp` + `ioniqapp.service` e riavvia.  
Rollback via USB:
```sh
./deploy/make_usb.sh --uninstall /Volumes/<STICK>
```
