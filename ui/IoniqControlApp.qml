import QtQuick 2.3
import HMIEVENTS 1.0

/*
 * IoniqControlApp.qml - Native OOTB Hyundai Gen5W eco3.0 styled app (1920x720, Qt 5.4).
 * Matches Hyundai's stock Settings/EV design language:
 *   - Auto-adapts live to Day (#GUI_DAY) and Night (#GUI_NIGHT) themes
 *   - Uses genuine Hyundai fonts (HKMC_FONT_R / HKMC_FONT_B) and OEM beep feedback
 *   - Authentic 90px OEM Title Bar + 380px Left Category Rail + Split Settings View
 *   - Built-in Settings tab with persistent English / Italiano / Français language switch (English default)
 * Pure QtQuick 2.3 + ES5 JavaScript.
 */
Rectangle {
    id: appRoot
    width: 1920
    height: 720

    // Live Day / Night detection straight from AppHomeModel
    property bool isDay: (typeof AppHomeModel !== "undefined" && AppHomeModel.dayLightSuffix === "#GUI_DAY")

    // Language ("it" | "en" | "fr") persisted in /rw_data/ioniqapp/settings.conf (English default)
    property string appLang: "en"
    function tr(itText, enText, frText) {
        if (appLang === "fr") return frText;
        return appLang === "en" ? enText : itText;
    }

    // Authentic Hyundai Gen5W eco3.0 Day & Night Color Tokens
    property string cBg:            isDay ? "#F1F3F5" : "#14191F"
    property string cTitleBg:       isDay ? "#EAECEF" : "#1B222A"
    property string cRailBg:        isDay ? "#ECEFF2" : "#171D24"
    property string cRailActiveBg:  isDay ? "#E2F2F8" : "#162A36"
    property string cRowPressed:    isDay ? "#DCEEF6" : "#1C3240"
    property string cCardBg:        isDay ? "#F8FAFB" : "#1C242D"
    property string cDivider:       isDay ? "#CFD6DC" : "#2B3540"
    property string cDividerStrong: isDay ? "#BFC8D0" : "#34414F"
    property string cBtnBg:         isDay ? "#F4F6F8" : "#222B35"
    property string cBtnBorder:     isDay ? "#BDC6CE" : "#3C4B5B"
    property string cBtnPressed:    isDay ? "#D9EEF7" : "#1A3E52"
    property string cText:          isDay ? "#49565E" : "#E8EEF2"
    property string cTextStrong:    isDay ? "#333F47" : "#FFFFFF"
    property string cTextSub:       isDay ? "#738088" : "#8FA0AE"
    property string cAccent:        isDay ? "#00A4E4" : "#22B8EB"
    property string cTeal:          isDay ? "#00B59A" : "#14D4B6"
    property string cWarn:          isDay ? "#D97706" : "#F59E0B"
    property string cDanger:        isDay ? "#C93B3B" : "#EF5350"
    property string cSwitchOff:     isDay ? "#C4CDD4" : "#3A4652"
    property string cToastBg:       isDay ? "#34414A" : "#243240"
    property string cToastErrBg:    isDay ? "#9B2C2C" : "#7F1D1D"

    color: cBg

    signal closeRequested()

    property string apiBase: "http://127.0.0.1:8787"
    property int currentTab: 0          // 0=CarPlay&SSH, 1=Vehicle, 2=Wi-Fi Details, 3=Wi-Fi Networks, 4=Tools&Logs, 5=Settings
    property bool backendOnline: false
    property bool mockMode: false
    property bool busy: false
    property string busyLabel: ""
    property string toastText: ""
    property bool toastIsError: false

    // Live state populated from GET /api/status
    property bool cpInstalled: false
    property bool cpAutostart: false
    property bool cpShimLoaded: true
    property bool cpIap2bt: false
    property bool cpApActive: false
    property bool cpStarting: false
    property bool cpWiredboot: false
    property bool cpHudshimLoaded: false
    property bool cpHudshimActive: false
    property bool cpHudshimEnabled: true
    property string cpApSsid: "IONIQ6-CarPlay"
    property bool cpRebootPending: false
    property string cpEvSoc: ""
    property string cpWirelessMode: "both"
    property bool sshRunning: false
    property int sshPort: 2222
    property bool sshBinPresent: true
    property string sshIp: ""
    property string sshCmd: ""

    property bool confirmSkipEnabled: false
    property bool confirmSkipBound: false

    // Tier 1 + Tier 2 vehicle, OTA, star key, remote climate, statusbar, CAN & logs state
    property bool precondRunning: false
    property int precondElapsed: 0
    property int precondMax: 1800
    property bool otaEnabled: false
    property bool otaWatcher: false
    property string otaClientState: "unknown"
    property string otaLastCheck: "none"
    property string starKeyMode: "off"
    property bool starKeyWatcher: false
    property string sliMode: "off"
    property bool sliWatcher: false
    property string sliLastEvent: "none"
    property string rcSeats: "off"
    property bool rcLogEnabled: false
    property bool rcWatcher: false
    property bool statusBarEnabled: true
    property bool statusBarBound: false
    property bool canLogRunning: false
    property string canLogFile: ""
    property int canLogLines: 0
    property real canLogSize: 0
    property string bootLogoPreset: "stock"
    property bool bootLogoMounted: false
    property real bootLogoCachedBytes: 0
    property string bootLogoUsbMp4: ""
    property var bootLogoPresets: [
        { id: "stock",      it: "Stock — Hyundai E New",  en: "Stock — Hyundai E New", fr: "Stock — Hyundai E New",  sub: "hyundaiENew.mp4" },
        { id: "hyundaiN",   it: "Hyundai N",              en: "Hyundai N", fr: "Hyundai N",              sub: "hyundaiN.mp4" },
        { id: "hyundaiE",   it: "Hyundai E (Classico)",   en: "Hyundai E (Classic)", fr: "Hyundai E (Classique)",    sub: "hyundaiE.mp4" },
        { id: "hyundaiNew", it: "Hyundai New",            en: "Hyundai New", fr: "Hyundai New",            sub: "hyundaiNew.mp4" },
        { id: "genesis",    it: "Genesis",                en: "Genesis", fr: "Genesis",                sub: "genesis.mp4" },
        { id: "genesisN",   it: "Genesis N",              en: "Genesis N", fr: "Genesis N",              sub: "genesisN.mp4" },
        { id: "kiaN",       it: "Kia N",                  en: "Kia N", fr: "Kia N",                  sub: "kiaN.mp4" },
        { id: "kiaE",       it: "Kia EV",                 en: "Kia EV", fr: "Kia EV",                 sub: "kiaE.mp4" },
        { id: "usb",        it: "Custom da USB (.mp4)",   en: "USB Custom (.mp4)", fr: "Perso. depuis USB (.mp4)",      sub: "/media/usb/*.mp4" }
    ]

    // Tools & Logs sub-tab state
    property int toolsSubTab: 0         // 0=Logs&Export, 1=CAN Logger, 2=Run from USB, 3=Boot Logo
    property string selectedLogKey: ""
    property string selectedLogName: ""
    property string selectedLogContent: ""
    property bool selectedLogTruncated: false
    property bool logLoading: false
    property string canPreviewText: ""
    property string selectedUsbPath: ""
    property string selectedUsbName: ""
    property string selectedUsbMount: ""
    property real selectedUsbSize: 0
    property string usbRunOutput: ""

    FontLoader { id: monoFont; source: "file:///usr/share/fonts/ttf/LiberationMono-Regular.ttf" }

    property bool wifiHasRadio: true
    property string wifiIface: "wlan0"
    property string wifiMode: "disconnected"
    property bool wifiConnected: false
    property string wifiSsid: ""
    property string wifiBssid: ""
    property string wifiIpv4: ""
    property string wifiIpv6: ""
    property string wifiMac: ""
    property int wifiFreq: 0
    property int wifiChannel: 0
    property int wifiSignal: 0
    property int wifiBars: 0
    property string wifiWpaState: ""
    property string wifiSecurity: ""
    property string wifiGateway: ""
    property int wifiApClients: 0
    property real wifiRxBytes: 0
    property real wifiTxBytes: 0

    property int sysUptime: 0
    property string sysHostname: "Gen5W"
    property string sysFwVersion: ""
    property string sysCarType: ""
    property string sysLcdType: ""

    property bool scanInProgress: false
    property bool scanApBlocked: false
    property bool showSavedOnly: false
    property int savedVersion: 0
    property var savedLookup: ({})
    property bool kbVisible: false
    property string kbFlow: ""
    property string pendingSsid: ""
    property bool rebootModalVisible: false

    ListModel { id: scanModel }
    ListModel { id: savedModel }
    ListModel { id: logsModel }
    ListModel { id: usbFilesModel }

    // Block clicks from falling through to Home grid underneath
    MouseArea {
        anchors.fill: parent
        onClicked: {}
    }

    function playBeep() {
        if (typeof QML_Handler !== "undefined") {
            QML_Handler.qmlSendEvtKey(HMIEVENTS.EVT_HOME_SOUND_BEEP_PLAY);
        }
    }

    function showToast(msg, isErr) {
        toastText = msg || "";
        toastIsError = !!isErr;
        toastTimer.restart();
    }

    function formatBytes(b) {
        if (!b || b <= 0) return "0 B";
        if (b < 1024) return Math.round(b) + " B";
        if (b < 1048576) return (b / 1024).toFixed(1) + " KB";
        if (b < 1073741824) return (b / 1048576).toFixed(1) + " MB";
        return (b / 1073741824).toFixed(2) + " GB";
    }

    function formatUptime(sec) {
        if (!sec || sec <= 0) return "-";
        var h = Math.floor(sec / 3600);
        var m = Math.floor((sec % 3600) / 60);
        var s = Math.floor(sec % 60);
        if (h > 0) return h + "h " + m + "m";
        if (m > 0) return m + "m " + s + "s";
        return s + "s";
    }

    function isNetworkSaved(ssid) {
        var _v = savedVersion; // reactive dependency
        return !!(ssid && savedLookup && savedLookup[ssid]);
    }

    function wifiModeLabel() {
        if (!wifiHasRadio || wifiMode === "no_radio") return tr("Nessuna radio Wi-Fi", "No Wi-Fi radio", "Aucun module Wi-Fi");
        if (wifiMode === "ap") return wifiFreq > 0 ? ("CarPlay AP (" + bandLabel(wifiFreq) + ")") : "CarPlay AP";
        if (wifiMode === "client") return tr("Client Wi-Fi", "Wi-Fi Client", "Client Wi-Fi");
        return tr("Disconnesso", "Disconnected", "Déconnecté");
    }

    function bandLabel(freq) {
        if (!freq || freq <= 0) return "-";
        return freq >= 5000 ? "5 GHz" : "2.4 GHz";
    }

    property bool isDestroyed: false
    property bool statusInFlight: false
    property int statusGen: 0
    property var statusXhr: null
    property var actionXhr: null
    property var scanXhr: null
    property var actionCbRef: null
    property var scanCbRef: null

    function apiRequest(method, path, body, cb, channel, timeoutMs) {
        if (isDestroyed) return;
        var xhr = new XMLHttpRequest();
        var settled = false;
        var finish = function(err, data) {
            if (settled) return;
            settled = true;
            if (channel === "status") { statusWatchdog.stop(); statusXhr = null; statusInFlight = false; }
            else if (channel === "action") { actionWatchdog.stop(); actionXhr = null; actionCbRef = null; }
            else if (channel === "scan") { scanWatchdog.stop(); scanXhr = null; scanCbRef = null; }
            if (!isDestroyed && cb) cb(err, data);
        };
        if (channel === "status") {
            statusXhr = xhr;
            statusWatchdog.interval = timeoutMs || 12000;
            statusWatchdog.restart();
        } else if (channel === "action") {
            actionXhr = xhr;
            actionCbRef = finish;
            actionWatchdog.interval = timeoutMs || 35000;
            actionWatchdog.restart();
        } else if (channel === "scan") {
            scanXhr = xhr;
            scanCbRef = finish;
            scanWatchdog.interval = timeoutMs || 25000;
            scanWatchdog.restart();
        }
        xhr.open(method, apiBase + path);
        if (method === "POST") {
            xhr.setRequestHeader("Content-Type", "application/x-www-form-urlencoded");
        }
        xhr.onreadystatechange = function() {
            if (isDestroyed || settled) return;
            if (xhr.readyState === XMLHttpRequest.DONE) {
                if (xhr.status >= 200 && xhr.status < 300) {
                    try {
                        var data = JSON.parse(xhr.responseText);
                        finish(null, data);
                    } catch (e) {
                        finish(tr("Risposta JSON non valida", "Invalid JSON response", "Réponse JSON invalide"), null);
                    }
                } else {
                    finish(tr("Backend non raggiungibile (HTTP ", "Backend unreachable (HTTP ", "Backend injoignable (HTTP ") + xhr.status + ")", null);
                }
            }
        };
        xhr.send(body || null);
    }

    Timer {
        id: statusWatchdog
        interval: 12000
        repeat: false
        onTriggered: {
            if (statusXhr) { try { statusXhr.abort(); } catch (e) {} statusXhr = null; }
            statusInFlight = false;
            backendOnline = false;
        }
    }

    Timer {
        id: actionWatchdog
        interval: 35000
        repeat: false
        onTriggered: {
            if (actionXhr) { try { actionXhr.abort(); } catch (e) {} actionXhr = null; }
            var fn = actionCbRef;
            actionCbRef = null;
            if (fn) fn(tr("Timeout richiesta backend", "Backend request timed out", "Délai du backend dépassé"), null);
            else { busy = false; busyLabel = ""; }
        }
    }

    Timer {
        id: scanWatchdog
        interval: 25000
        repeat: false
        onTriggered: {
            if (scanXhr) { try { scanXhr.abort(); } catch (e) {} scanXhr = null; }
            var fn = scanCbRef;
            scanCbRef = null;
            if (fn) fn(tr("Timeout scansione Wi-Fi", "Wi-Fi scan timed out", "Délai du scan Wi-Fi dépassé"), null);
            else { scanInProgress = false; }
        }
    }

    function fetchStatus() {
        if (isDestroyed || statusInFlight) return;
        statusInFlight = true;
        statusGen += 1;
        var myGen = statusGen;
        apiRequest("GET", "/api/status", null, function(err, d) {
            if (myGen !== statusGen || busy) return;
            if (err || !d || !d.ok) {
                backendOnline = false;
                return;
            }
            backendOnline = true;
            mockMode = !!d.mock;
            if (d.settings && d.settings.lang) {
                appLang = (d.settings.lang === "it" || d.settings.lang === "fr") ? d.settings.lang : "en";
            }
            if (d.confirm) {
                confirmSkipEnabled = !!d.confirm.skip_enabled;
                confirmSkipBound = !!d.confirm.bound;
            }
            if (d.precond) {
                precondRunning = !!d.precond.running;
                precondElapsed = d.precond.elapsed_s || 0;
                precondMax = d.precond.max_s || 1800;
            }
            if (d.ota) {
                otaEnabled = !!d.ota.enabled;
                otaWatcher = !!d.ota.watcher;
                otaClientState = d.ota.client_state || "unknown";
                otaLastCheck = d.ota.last_check || "none";
            }
            if (d.starkey) {
                starKeyMode = d.starkey.mode || "off";
                starKeyWatcher = !!d.starkey.watcher;
            }
            if (d.sli) {
                sliMode = d.sli.mode || "off";
                sliWatcher = !!d.sli.watcher;
                sliLastEvent = d.sli.last_event || "none";
            }
            if (d.rclimate) {
                rcSeats = d.rclimate.seats || "off";
                rcLogEnabled = !!d.rclimate.log_enabled;
                rcWatcher = !!d.rclimate.watcher;
            }
            if (d.statusbar) {
                statusBarEnabled = (d.statusbar.enabled !== false);
                statusBarBound = !!d.statusbar.bound;
            }
            if (d.canlog) {
                canLogRunning = !!d.canlog.running;
                canLogFile = d.canlog.file || "";
                canLogLines = d.canlog.lines || 0;
                canLogSize = d.canlog.size_bytes || 0;
            }
            if (d.bootlogo) {
                bootLogoPreset = d.bootlogo.preset || "stock";
                bootLogoMounted = !!d.bootlogo.mounted;
                bootLogoCachedBytes = d.bootlogo.cached_bytes || 0;
                bootLogoUsbMp4 = d.bootlogo.usb_mp4 || "";
            }
            if (d.carplay) {
                cpInstalled = !!d.carplay.installed;
                cpAutostart = !!d.carplay.autostart;
                cpShimLoaded = (d.carplay.shim_loaded !== false);
                cpIap2bt = !!d.carplay.iap2bt_running;
                cpApActive = !!d.carplay.ap_active;
                cpStarting = !!d.carplay.starting;
                cpWiredboot = !!d.carplay.wiredboot;
                cpHudshimLoaded = !!d.carplay.hudshim_loaded;
                cpHudshimActive = !!d.carplay.hudshim_active;
                cpHudshimEnabled = (d.carplay.hudshim_enabled !== false);
                cpApSsid = d.carplay.ap_ssid || "IONIQ6-CarPlay";
                cpRebootPending = !!d.carplay.reboot_pending;
                cpEvSoc = d.carplay.ev_soc || "";
                cpWirelessMode = d.carplay.wireless_mode || "both";
            }
            if (d.ssh) {
                sshRunning = !!d.ssh.running;
                sshPort = d.ssh.port || 2222;
                sshBinPresent = (d.ssh.binary_present !== false);
                sshIp = d.ssh.ip || "";
                sshCmd = d.ssh.cmd || "";
            }
            if (d.wifi) {
                wifiHasRadio = (d.wifi.has_radio !== false);
                wifiIface = d.wifi.iface || "wlan0";
                wifiMode = d.wifi.mode || "disconnected";
                wifiConnected = !!d.wifi.connected;
                wifiSsid = d.wifi.ssid || "";
                wifiBssid = d.wifi.bssid || "";
                wifiIpv4 = d.wifi.ipv4 || "";
                wifiIpv6 = d.wifi.ipv6_ll || "";
                wifiMac = d.wifi.mac || "";
                wifiFreq = d.wifi.freq_mhz || 0;
                wifiChannel = d.wifi.channel || 0;
                wifiSignal = d.wifi.signal_dbm || 0;
                wifiBars = d.wifi.signal_bars || 0;
                wifiWpaState = d.wifi.wpa_state || "";
                wifiSecurity = d.wifi.security || "";
                wifiGateway = d.wifi.gateway || "";
                wifiApClients = d.wifi.ap_clients || 0;
                wifiRxBytes = d.wifi.rx_bytes || 0;
                wifiTxBytes = d.wifi.tx_bytes || 0;
            }
            if (d.system) {
                sysUptime = d.system.uptime_s || 0;
                sysHostname = d.system.hostname || "Gen5W";
                sysFwVersion = d.system.fw_version || "";
                sysCarType = d.system.car_type || "";
                sysLcdType = d.system.lcd_type || "";
            }
        }, "status", 12000);
    }

    function runAction(label, path, body, afterCb, customSuccessMsg) {
        if (busy || isDestroyed) return;
        busy = true;
        busyLabel = label;
        statusGen += 1;
        var tmo = (path === "/api/wifi/connect") ? 50000 : 35000;
        apiRequest("POST", path, body, function(err, d) {
            busy = false;
            busyLabel = "";
            if (err) {
                showToast(err, true);
            } else if (!d || !d.ok) {
                showToast((d && d.message) ? d.message : tr("Operazione fallita", "Operation failed", "Échec de l'opération"), true);
            } else {
                showToast(customSuccessMsg || d.message || tr("Operazione completata", "Done", "Opération terminée"), false);
            }
            fetchStatus();
            if (afterCb) afterCb(err, d);
        }, "action", tmo);
    }

    function setLanguage(langCode) {
        if (busy || (langCode !== "it" && langCode !== "en" && langCode !== "fr")) return;
        appLang = langCode;
        runAction(
            tr("Salvataggio lingua...", "Saving language...", "Enregistrement de la langue..."),
            "/api/settings/lang",
            "lang=" + langCode,
            null,
            tr("Lingua impostata su Italiano.", "Language set to English.", "Langue réglée sur Français.")
        );
    }

    function scanWifi() {
        if (scanInProgress || isDestroyed) return;
        scanInProgress = true;
        apiRequest("GET", "/api/wifi/scan", null, function(err, d) {
            scanInProgress = false;
            if (err || !d) {
                showToast(err || tr("Errore scansione Wi-Fi", "Wi-Fi scan error", "Erreur de scan Wi-Fi"), true);
                return;
            }
            scanApBlocked = !!d.ap_active;
            scanModel.clear();
            if (d.networks && d.networks.length) {
                for (var i = 0; i < d.networks.length; i++) {
                    var n = d.networks[i];
                    scanModel.append({
                        ssid: n.ssid || "",
                        bssid: n.bssid || "",
                        freq_mhz: n.freq_mhz || 0,
                        channel: n.channel || 0,
                        signal_dbm: n.signal_dbm || -90,
                        signal_bars: n.signal_bars || 0,
                        security: n.security || "WPA2",
                        bands: n.bands || "",
                        saved: !!n.saved
                    });
                }
            }
            if (!d.ok) {
                showToast(d.message || tr("Errore scansione Wi-Fi", "Wi-Fi scan failed", "Échec du scan Wi-Fi"), true);
            } else if (d.ap_active) {
                showToast(tr("CarPlay AP attivo su wlan0. Spegni AP per cercare reti Wi-Fi.", "CarPlay AP is active on wlan0. Pause AP to scan Wi-Fi.", "L'AP CarPlay est actif sur wlan0. Mettez l'AP en pause pour scanner le Wi-Fi."), false);
            } else if (scanModel.count === 0) {
                showToast(tr("Nessuna rete trovata. Riprova tra 2 secondi.", "No networks found. Try again in a moment.", "Aucun réseau trouvé. Réessayez dans un instant."), false);
            }
        }, "scan", 25000);
    }

    function fetchSavedWifi() {
        apiRequest("GET", "/api/wifi/saved", null, function(err, d) {
            if (err || !d || !d.ok) return;
            savedModel.clear();
            var map = {};
            if (d.networks && d.networks.length) {
                for (var i = 0; i < d.networks.length; i++) {
                    var n = d.networks[i];
                    var s = n.ssid || "";
                    if (s) map[s] = true;
                    savedModel.append({
                        ssid: s,
                        security: n.security || "WPA2",
                        has_psk: !!n.has_psk
                    });
                }
            }
            savedLookup = map;
            savedVersion += 1;
        });
    }

    function connectToNetwork(ssid, psk, useSaved) {
        var body = "ssid=" + encodeURIComponent(ssid)
                 + "&psk=" + encodeURIComponent(psk || "")
                 + "&use_saved=" + (useSaved ? "1" : "0");
        runAction(
            tr("Connessione a ", "Connecting to ", "Connexion à ") + ssid + "...",
            "/api/wifi/connect",
            body,
            function(err, d) {
                fetchSavedWifi();
                if (d && d.ok) {
                    showToast(tr("Connesso a ", "Connected to ", "Connecté à ") + ssid + (d.ipv4 ? (" (" + d.ipv4 + ")") : ""), false);
                } else if (d && useSaved && (d.error === "assoc_failed" || d.error === "missing_psk")) {
                    openPasswordKeyboard(ssid);
                }
            }
        );
    }

    function openPasswordKeyboard(ssid) {
        pendingSsid = ssid;
        kbFlow = "connect_psk";
        touchKb.title = tr("Password Wi-Fi", "Wi-Fi Password", "Mot de passe Wi-Fi");
        touchKb.subtitle = tr("Rete: ", "Network: ", "Réseau : ") + ssid;
        touchKb.passwordMode = true;
        touchKb.showPassword = false;
        touchKb.allowEmpty = false;
        touchKb.minLength = 8;
        touchKb.maxLength = 63;
        touchKb.allowHex64 = true;
        touchKb.confirmLabel = tr("Connetti", "Connect", "Connecter");
        touchKb.placeholderText = "";
        touchKb.text = "";
        touchKb.shifted = false;
        touchKb.capsLock = false;
        touchKb.symbolMode = false;
        kbVisible = true;
    }

    function openManualSsidKeyboard() {
        pendingSsid = "";
        kbFlow = "manual_ssid";
        touchKb.title = tr("Connetti a rete manuale", "Join Hidden / Manual Network", "Réseau masqué / manuel");
        touchKb.subtitle = tr("Passo 1/2: nome rete (SSID)", "Step 1/2: network name (SSID)", "Étape 1/2 : nom du réseau (SSID)");
        touchKb.passwordMode = false;
        touchKb.showPassword = true;
        touchKb.allowEmpty = false;
        touchKb.minLength = 1;
        touchKb.maxLength = 32;
        touchKb.allowHex64 = false;
        touchKb.confirmLabel = tr("Avanti", "Next", "Suivant");
        touchKb.placeholderText = "";
        touchKb.text = "";
        touchKb.shifted = false;
        touchKb.capsLock = false;
        touchKb.symbolMode = false;
        kbVisible = true;
    }

    function openCanMarkerKeyboard() {
        kbFlow = "can_marker";
        touchKb.title = tr("Marker bus CAN", "CAN Bus Marker", "Marqueur bus CAN");
        touchKb.subtitle = tr("Inserisci un'etichetta breve da salvare nel log CAN", "Enter a short label to stamp into the active CAN log", "Saisissez un libellé court à insérer dans le log CAN actif");
        touchKb.passwordMode = false;
        touchKb.showPassword = true;
        touchKb.allowEmpty = false;
        touchKb.minLength = 1;
        touchKb.maxLength = 60;
        touchKb.allowHex64 = false;
        touchKb.confirmLabel = tr("Salva", "Stamp", "Insérer");
        touchKb.placeholderText = tr("Inserisci testo marker...", "Enter marker label...", "Libellé du marqueur...");
        touchKb.text = "";
        touchKb.shifted = false;
        touchKb.capsLock = false;
        touchKb.symbolMode = false;
        kbVisible = true;
    }

    function fetchLogsList(autoSelectFirst) {
        apiRequest("GET", "/api/logs/list", null, function(err, d) {
            if (err || !d || !d.ok) return;
            logsModel.clear();
            var keepFound = false;
            if (d.files && d.files.length) {
                for (var i = 0; i < d.files.length; i++) {
                    var f = d.files[i];
                    if (f.key === selectedLogKey) keepFound = true;
                    logsModel.append({
                        key: f.key || "",
                        name: f.name || "",
                        group: f.group || "app",
                        size: f.size || 0
                    });
                }
            }
            if (keepFound && selectedLogKey.length > 0) {
                readLogFile(selectedLogKey, selectedLogName);
            } else if (autoSelectFirst && logsModel.count > 0) {
                var first = logsModel.get(0);
                readLogFile(first.key, first.name);
            } else if (!keepFound) {
                selectedLogKey = "";
                selectedLogName = "";
                selectedLogContent = "";
                selectedLogTruncated = false;
            }
        });
    }

    function readLogFile(key, name) {
        if (!key) return;
        selectedLogKey = key;
        selectedLogName = name || key;
        logLoading = true;
        apiRequest("GET", "/api/logs/read?extra=" + encodeURIComponent(key), null, function(err, d) {
            logLoading = false;
            if (err || !d || !d.ok) {
                selectedLogContent = tr("Impossibile leggere il file di log.", "Unable to read log file.", "Impossible de lire le fichier log.");
                selectedLogTruncated = false;
                return;
            }
            selectedLogContent = d.content || tr("(file vuoto)", "(empty file)", "(fichier vide)");
            selectedLogTruncated = !!d.truncated;
        });
    }

    function refreshCanPreview() {
        apiRequest("GET", "/api/logs/read?extra=" + encodeURIComponent("app/can-log.log"), null, function(err, d) {
            if (err || !d || !d.ok) {
                canPreviewText = tr(
                    "Nessun log CAN presente.\nAttiva il logger CAN a sinistra per iniziare la cattura dal trace DLT.",
                    "No CAN log yet.\nTurn on CAN logging on the left to start capturing from the DLT trace.",
                    "Aucun log CAN pour l'instant.\nActivez l'enregistrement CAN à gauche pour lancer la capture depuis la trace DLT."
                );
                return;
            }
            canPreviewText = d.content || "";
        });
    }

    function fetchUsbFiles() {
        apiRequest("GET", "/api/usb/list", null, function(err, d) {
            if (err || !d || !d.ok) return;
            usbFilesModel.clear();
            var keepFound = false;
            if (d.files && d.files.length) {
                for (var i = 0; i < d.files.length; i++) {
                    var f = d.files[i];
                    if (f.path === selectedUsbPath) keepFound = true;
                    usbFilesModel.append({
                        path: f.path || "",
                        name: f.name || "",
                        mount: f.mount || "",
                        size: f.size || 0
                    });
                }
            }
            if (!keepFound) {
                if (usbFilesModel.count > 0) {
                    var f0 = usbFilesModel.get(0);
                    selectedUsbPath = f0.path;
                    selectedUsbName = f0.name;
                    selectedUsbMount = f0.mount;
                    selectedUsbSize = f0.size;
                } else {
                    selectedUsbPath = "";
                    selectedUsbName = "";
                    selectedUsbMount = "";
                    selectedUsbSize = 0;
                }
            }
        });
    }

    function refreshUsbRunOutput() {
        apiRequest("GET", "/api/logs/read?extra=" + encodeURIComponent("app/usb-run.log"), null, function(err, d) {
            if (err || !d || !d.ok) {
                usbRunOutput = tr("Nessun output recente (esegui uno script da USB).", "No recent run output (execute a script from USB).", "Aucune sortie récente (exécutez un script depuis l'USB).");
                return;
            }
            usbRunOutput = d.content || "";
        });
    }

    function seatLevelLabel(lvl) {
        if (lvl === "6") return tr("Basso", "Low", "Bas");
        if (lvl === "7") return tr("Medio", "Med", "Moy.");
        if (lvl === "8") return tr("Alto", "High", "Haut");
        return "Off";
    }

    function starModeLabel(m) {
        if (m === "control") return "IONIQ Control";
        if (m === "precond") return tr("Precondiz.", "Pre-cond.", "Précond.");
        return "Off";
    }

    function sliModeLabel(m) {
        if (m === "can4ae") return "CAN 4AE";
        if (m === "oem") return "OEM";
        return "Off";
    }

    function bootLogoLabel(pid) {
        for (var i = 0; i < bootLogoPresets.length; i++) {
            if (bootLogoPresets[i].id === pid) {
                return tr(bootLogoPresets[i].it, bootLogoPresets[i].en, bootLogoPresets[i].fr);
            }
        }
        return pid || "Stock";
    }
    Timer {
        id: pollTimer
        interval: 3500
        repeat: true
        running: appRoot.visible && !(typeof AppHomeModel !== "undefined" && AppHomeModel.isAtOtherApp)
        onTriggered: {
            if (!busy && !kbVisible) fetchStatus();
        }
    }

    Timer {
        id: toastTimer
        interval: 4500
        repeat: false
        onTriggered: toastText = ""
    }

    Component.onCompleted: {
        fetchStatus();
        fetchSavedWifi();
    }

    Component.onDestruction: {
        isDestroyed = true;
        pollTimer.stop();
        statusWatchdog.stop();
        actionWatchdog.stop();
        scanWatchdog.stop();
        if (statusXhr) { try { statusXhr.abort(); } catch (e) {} statusXhr = null; }
        if (actionXhr) { try { actionXhr.abort(); } catch (e) {} actionXhr = null; }
        if (scanXhr) { try { scanXhr.abort(); } catch (e) {} scanXhr = null; }
    }

    // =========================================================================
    // OEM TITLE BAR (y: 90..180, height: 90px)
    // =========================================================================
    Rectangle {
        id: titleBar
        x: 0; y: 90; width: 1920; height: 90
        color: cTitleBg
        z: 10

        Rectangle {
            anchors.top: parent.top; anchors.left: parent.left; anchors.right: parent.right
            height: 1; color: cDivider
        }

        // Left OEM Title Buttons
        Row {
            anchors.left: parent.left; anchors.leftMargin: 16
            anchors.verticalCenter: parent.verticalCenter
            spacing: 10

            Rectangle {
                width: 174; height: 68; radius: 14
                color: backMa.pressed ? cBtnPressed : cBtnBg
                border.color: backMa.pressed ? cAccent : cBtnBorder
                border.width: 1
                Text {
                    anchors.centerIn: parent
                    text: "<  Home"
                    color: backMa.pressed ? cAccent : cText
                    font.family: "HKMC_FONT_R"
                    font.pixelSize: 32
                }
                MouseArea {
                    id: backMa; anchors.fill: parent
                    onClicked: { playBeep(); appRoot.closeRequested(); }
                }
            }

            Rectangle {
                width: cpRebootPending ? 280 : 196; height: 68; radius: 14
                color: rbTopMa.pressed ? cBtnPressed : cBtnBg
                border.color: cpRebootPending ? cWarn : (rbTopMa.pressed ? cAccent : cBtnBorder)
                border.width: cpRebootPending ? 2 : 1
                Text {
                    anchors.centerIn: parent
                    text: cpRebootPending ? tr("Riavvia (richiesto)", "Reboot (required)", "Redémarrer (requis)") : tr("Riavvia", "Reboot", "Redémarrer")
                    color: cpRebootPending ? cWarn : (rbTopMa.pressed ? cAccent : cText)
                    font.family: cpRebootPending ? "HKMC_FONT_B" : "HKMC_FONT_R"
                    font.pixelSize: 30
                }
                MouseArea {
                    id: rbTopMa; anchors.fill: parent
                    onClicked: { playBeep(); rebootModalVisible = true; }
                }
            }
        }

        // Centered OEM Bold Title
        Text {
            anchors.centerIn: parent
            text: "IONIQ Control"
            color: cText
            font.family: "HKMC_FONT_B"
            font.pixelSize: 42
        }

        // Right Status Indicator Pill
        Row {
            anchors.right: parent.right; anchors.rightMargin: 28
            anchors.verticalCenter: parent.verticalCenter
            spacing: 12

            Rectangle {
                width: 12; height: 12; radius: 6
                anchors.verticalCenter: parent.verticalCenter
                color: !backendOnline ? cDanger : (wifiConnected ? cTeal : cTextSub)
            }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                width: Math.min(implicitWidth, 640)
                horizontalAlignment: Text.AlignRight
                elide: Text.ElideRight
                textFormat: Text.PlainText
                text: !backendOnline
                      ? tr("Servizio offline", "Service offline", "Service hors ligne")
                      : (wifiConnected ? (wifiSsid + (wifiIpv4 ? (" · " + wifiIpv4) : "")) : tr("Wi-Fi disconnesso", "Wi-Fi disconnected", "Wi-Fi déconnecté"))
                color: cTextSub
                font.family: "HKMC_FONT_R"
                font.pixelSize: 26
            }
        }

        Rectangle {
            anchors.bottom: parent.bottom; anchors.left: parent.left; anchors.right: parent.right
            height: 2; color: cDividerStrong
        }
        Rectangle {
            x: 0; y: 90; width: 1920; height: 8
            gradient: Gradient {
                GradientStop { position: 0.0; color: isDay ? "#18000000" : "#40000000" }
                GradientStop { position: 1.0; color: "#00000000" }
            }
        }
    }

    // =========================================================================
    // LEFT CATEGORY MENU (x: 0..380, y: 180..720) — 6 OOTB Hyundai Tabs
    // =========================================================================
    Rectangle {
        id: leftRail
        x: 0; y: 180; width: 380; height: 540
        color: cRailBg

        Column {
            anchors.top: parent.top
            anchors.left: parent.left
            anchors.right: parent.right

            Repeater {
                model: [
                    { title: "CarPlay & SSH", sub: tr("Connessioni, OTA e boot", "Wireless, OTA & boot", "Sans fil, OTA et boot") },
                    { title: tr("Veicolo & Comandi", "Vehicle & Controls", "Véhicule et commandes"), sub: tr("Precond., sedili, barra", "Precond., seats, bar", "Précond., sièges, barre") },
                    { title: tr("Dettagli Wi-Fi", "Wi-Fi Details", "Détails Wi-Fi"), sub: tr("IP, segnale e canale", "IP, signal & channel", "IP, signal et canal") },
                    { title: tr("Reti Wi-Fi", "Wi-Fi Networks", "Réseaux Wi-Fi"), sub: tr("Cerca e connetti", "Scan & connect", "Scan et connexion") },
                    { title: tr("Strumenti & Log", "Tools & Logs", "Outils et logs"), sub: tr("Log, CAN, USB e Logo", "Logs, CAN, USB & Logo", "Logs, CAN, USB et logo") },
                    { title: tr("Impostazioni", "Settings", "Paramètres"), sub: tr("Lingua e info app", "Language & app info", "Langue et infos app") }
                ]
                delegate: Rectangle {
                    width: 378
                    height: 80
                    property bool active: appRoot.currentTab === index
                    color: tabMa.pressed ? cRowPressed : (active ? cRailActiveBg : "transparent")

                    Column {
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.left: parent.left; anchors.leftMargin: 30
                        anchors.right: parent.right; anchors.rightMargin: 18
                        spacing: 2

                        Text {
                            text: modelData.title
                            color: parent.parent.active ? cAccent : cText
                            font.family: parent.parent.active ? "HKMC_FONT_B" : "HKMC_FONT_R"
                            font.pixelSize: 28
                            elide: Text.ElideRight
                            width: parent.width
                        }
                        Text {
                            text: modelData.sub
                            color: parent.parent.active ? cAccent : cTextSub
                            opacity: parent.parent.active ? 0.85 : 1.0
                            font.family: "HKMC_FONT_R"
                            font.pixelSize: 19
                            elide: Text.ElideRight
                            width: parent.width
                        }
                    }

                    Rectangle {
                        anchors.bottom: parent.bottom
                        anchors.left: parent.left; anchors.right: parent.right
                        height: parent.active ? 3 : 1
                        color: parent.active ? cAccent : cDivider
                    }

                    MouseArea {
                        id: tabMa
                        anchors.fill: parent
                        onClicked: {
                            playBeep();
                            appRoot.currentTab = index;
                            fetchStatus();
                            if (index === 3) {
                                fetchSavedWifi();
                                if (scanModel.count === 0) scanWifi();
                            } else if (index === 4) {
                                if (toolsSubTab === 0) fetchLogsList(true);
                                else if (toolsSubTab === 1) refreshCanPreview();
                                else if (toolsSubTab === 2) { fetchUsbFiles(); refreshUsbRunOutput(); }
                                else fetchStatus();
                            }
                        }
                    }
                }
            }
        }

        Text {
            anchors.left: parent.left; anchors.leftMargin: 30
            anchors.bottom: parent.bottom; anchors.bottomMargin: 18
            text: (mockMode ? "VM Mock · " : "Gen5W_L · ") + "Uptime " + formatUptime(sysUptime)
            color: cTextSub
            font.family: "HKMC_FONT_R"
            font.pixelSize: 20
        }

        Rectangle {
            anchors.right: parent.right; anchors.top: parent.top; anchors.bottom: parent.bottom
            width: 2; color: cDividerStrong
        }
    }

    // =========================================================================
    // MAIN CONTENT AREA (x: 380..1920, y: 180..720)
    // =========================================================================
    Item {
        id: contentArea
        x: 380; y: 180; width: 1540; height: 540

        // Floating OEM Toast Notification
        Rectangle {
            id: toastBanner
            visible: toastText.length > 0
            x: 36; y: parent.height - 76; width: parent.width - 72; height: 58; radius: 12
            z: 90
            color: toastIsError ? cToastErrBg : cToastBg

            Text {
                anchors.verticalCenter: parent.verticalCenter
                anchors.left: parent.left; anchors.leftMargin: 24
                anchors.right: parent.right; anchors.rightMargin: 96
                text: toastText
                color: "#FFFFFF"
                font.family: "HKMC_FONT_R"
                font.pixelSize: 25
                elide: Text.ElideRight
            }

            Text {
                anchors.verticalCenter: parent.verticalCenter
                anchors.right: parent.right; anchors.rightMargin: 26
                text: "OK"
                color: "#7DD3FC"
                font.family: "HKMC_FONT_B"
                font.pixelSize: 24
            }
            MouseArea {
                anchors.fill: parent
                onClicked: { playBeep(); toastText = ""; }
            }
        }

        // =====================================================================
        // TAB 0: CARPLAY & SSH (plus Auto-Confirm & OTA Guard)
        // =====================================================================
        Item {
            visible: appRoot.currentTab === 0
            anchors.fill: parent

            Flickable {
                x: 0; y: 0; width: 950; height: parent.height
                contentWidth: width
                contentHeight: tab0Col.height
                clip: true
                boundsBehavior: Flickable.StopAtBounds

                Column {
                    id: tab0Col
                    width: 950

                // Row 1: CarPlay Wireless (Live Toggle)
                Rectangle {
                    width: parent.width; height: 90
                    color: rowCpMa.pressed ? cRowPressed : "transparent"

                    Column {
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.left: parent.left; anchors.leftMargin: 36
                        anchors.right: cpSwitch.left; anchors.rightMargin: 24
                        spacing: 4

                        Text {
                            text: "CarPlay Wireless"
                            color: cTextStrong
                            font.family: "HKMC_FONT_R"
                            font.pixelSize: 32
                        }
                        Text {
                            text: cpApActive
                                  ? (tr("AP attivo (", "AP active (", "AP actif (") + cpApSsid + (wifiFreq > 0 ? (" · " + bandLabel(wifiFreq)) : "") + tr(") — tocca per mettere in pausa", ") — tap to pause", ") — touchez pour mettre en pause"))
                                  : (cpStarting
                                     ? tr("Avvio AP CarPlay in corso...", "Starting CarPlay AP...", "Démarrage de l'AP CarPlay...")
                                     : (cpWiredboot
                                        ? tr("Modalita wiredboot attiva — tocca per riattivare CarPlay Wireless", "Wiredboot mode active — tap to resume Wireless CarPlay", "Mode wiredboot actif — touchez pour réactiver CarPlay sans fil")
                                        : tr("In pausa — tocca per avviare AP e iap2bt senza riavvio", "Paused — tap to resume AP & iap2bt without reboot", "En pause — touchez pour relancer AP et iap2bt sans redémarrage")))
                            color: cpWiredboot ? cWarn : cTextSub
                            font.family: "HKMC_FONT_R"
                            font.pixelSize: 22
                            elide: Text.ElideRight
                            width: parent.width
                        }
                    }

                    Rectangle {
                        id: cpSwitch
                        anchors.right: parent.right; anchors.rightMargin: 36
                        anchors.verticalCenter: parent.verticalCenter
                        width: 104; height: 50; radius: 25
                        color: cpApActive ? cAccent : cSwitchOff

                        Rectangle {
                            width: 40; height: 40; radius: 20
                            y: 5
                            x: cpApActive ? 59 : 5
                            color: "#FFFFFF"
                            Behavior on x { NumberAnimation { duration: 150 } }
                        }
                    }

                    Rectangle {
                        anchors.bottom: parent.bottom; anchors.left: parent.left; anchors.right: parent.right
                        anchors.leftMargin: 32; anchors.rightMargin: 32
                        height: 1; color: cDivider
                    }

                    MouseArea {
                        id: rowCpMa; anchors.fill: parent
                        onClicked: {
                            playBeep();
                            if (cpApActive) {
                                runAction(
                                    tr("Arresto CarPlay AP (live)...", "Pausing CarPlay AP (live)...", "Mise en pause de l'AP CarPlay (à chaud)..."),
                                    "/api/carplay/live-off", "", null,
                                    tr("CarPlay AP in pausa (nessun riavvio). wlan0 libero per Wi-Fi!", "CarPlay AP paused (no reboot). wlan0 ready for Wi-Fi!", "AP CarPlay en pause (sans redémarrage). wlan0 prêt pour le Wi-Fi !")
                                );
                            } else {
                                runAction(
                                    tr("Avvio CarPlay Wireless (live)...", "Starting CarPlay Wireless (live)...", "Démarrage de CarPlay sans fil (à chaud)..."),
                                    "/api/carplay/live-on", "", null,
                                    cpShimLoaded
                                        ? tr("CarPlay Wireless attivo LIVE (nessun riavvio!).", "CarPlay Wireless active LIVE (no reboot!).", "CarPlay sans fil actif À CHAUD (sans redémarrage !).")
                                        : tr("AP CarPlay avviato. Riavvia una volta per audio AAC.", "CarPlay AP started. Reboot once for AAC audio.", "AP CarPlay démarré. Redémarrez une fois pour l'audio AAC.")
                                );
                            }
                        }
                    }
                }

                // Row 2: CarPlay Autostart at boot
                Rectangle {
                    width: parent.width; height: 90
                    color: rowBootMa.pressed ? cRowPressed : "transparent"

                    Column {
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.left: parent.left; anchors.leftMargin: 36
                        anchors.right: bootSwitch.left; anchors.rightMargin: 24
                        spacing: 4

                        Text {
                            text: tr("Avvio automatico CarPlay al boot", "CarPlay auto-start on boot", "Lancement auto de CarPlay au démarrage")
                            color: cTextStrong
                            font.family: "HKMC_FONT_R"
                            font.pixelSize: 32
                        }
                        Text {
                            text: cpShimLoaded
                                  ? tr("Shim audio AAC attivo — puoi alternare CarPlay e Wi-Fi/SSH senza riavvio", "AAC audio shim loaded — switch CarPlay & Wi-Fi/SSH without reboot", "Shim audio AAC chargé — basculez CarPlay et Wi-Fi/SSH sans redémarrage")
                                  : tr("Auto avviata senza shim AAC: attiva e riavvia una volta per l'audio", "Booted without AAC shim: enable and reboot once for wireless audio", "Démarré sans shim AAC : activez et redémarrez une fois pour l'audio sans fil")
                            color: cpShimLoaded ? cTextSub : cWarn
                            font.family: "HKMC_FONT_R"
                            font.pixelSize: 21
                            elide: Text.ElideRight
                            width: parent.width
                        }
                    }

                    Rectangle {
                        id: bootSwitch
                        anchors.right: parent.right; anchors.rightMargin: 36
                        anchors.verticalCenter: parent.verticalCenter
                        width: 104; height: 50; radius: 25
                        color: cpAutostart ? cAccent : cSwitchOff

                        Rectangle {
                            width: 40; height: 40; radius: 20
                            y: 5
                            x: cpAutostart ? 59 : 5
                            color: "#FFFFFF"
                            Behavior on x { NumberAnimation { duration: 150 } }
                        }
                    }

                    Rectangle {
                        anchors.bottom: parent.bottom; anchors.left: parent.left; anchors.right: parent.right
                        anchors.leftMargin: 32; anchors.rightMargin: 32
                        height: 1; color: cDivider
                    }

                    MouseArea {
                        id: rowBootMa; anchors.fill: parent
                        onClicked: {
                            playBeep();
                            if (cpAutostart) {
                                runAction(
                                    tr("Disattivazione avvio al boot...", "Disabling boot auto-start...", "Désactivation du lancement auto..."),
                                    "/api/carplay/autostart-off", "", null,
                                    tr("Avvio automatico CarPlay al boot: DISATTIVO.", "CarPlay boot auto-start: OFF.", "Lancement auto de CarPlay : DÉSACTIVÉ.")
                                );
                            } else {
                                runAction(
                                    tr("Attivazione avvio al boot...", "Enabling boot auto-start...", "Activation du lancement auto..."),
                                    "/api/carplay/autostart-on", "", null,
                                    tr("Avvio automatico CarPlay al boot: ATTIVO.", "CarPlay boot auto-start: ON.", "Lancement auto de CarPlay : ACTIVÉ.")
                                );
                            }
                        }
                    }
                }

                // Row 2b: Wireless Mode (Both / CarPlay / Android Auto)
                Rectangle {
                    visible: cpInstalled
                    width: parent.width; height: 90
                    color: "transparent"

                    Column {
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.left: parent.left; anchors.leftMargin: 36
                        anchors.right: cpModeSegRow.left; anchors.rightMargin: 20
                        spacing: 4

                        Text {
                            text: tr("Modalita Wireless", "Wireless Mode", "Mode sans fil")
                            color: cTextStrong
                            font.family: "HKMC_FONT_R"
                            font.pixelSize: 32
                        }
                        Text {
                            text: tr("Scegli CarPlay, Android Auto o entrambi (addioCable)", "Choose CarPlay, Android Auto, or both (addioCable)", "Choisissez CarPlay, Android Auto ou les deux (addioCable)")
                            color: cTextSub
                            font.family: "HKMC_FONT_R"
                            font.pixelSize: 21
                            elide: Text.ElideRight
                            width: parent.width
                        }
                    }

                    Row {
                        id: cpModeSegRow
                        anchors.right: parent.right; anchors.rightMargin: 32
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 8

                        Repeater {
                            model: [
                                { val: "both",    label: tr("Entrambi", "Both", "Les deux"), w: 124 },
                                { val: "carplay", label: "CarPlay",              w: 118 },
                                { val: "aa",      label: "Android Auto",         w: 158 }
                            ]
                            delegate: Rectangle {
                                width: modelData.w; height: 56; radius: 12
                                property bool sel: appRoot.cpWirelessMode === modelData.val
                                color: sel ? cAccent : (cpModeMa.pressed ? cBtnPressed : cBtnBg)
                                border.color: sel ? cAccent : cBtnBorder
                                border.width: 1
                                Text {
                                    anchors.centerIn: parent
                                    text: modelData.label
                                    color: parent.sel ? "#FFFFFF" : cText
                                    font.family: parent.sel ? "HKMC_FONT_B" : "HKMC_FONT_R"
                                    font.pixelSize: 22
                                }
                                MouseArea {
                                    id: cpModeMa; anchors.fill: parent
                                    onClicked: {
                                        playBeep();
                                        runAction(
                                            tr("Salvataggio modalita wireless...", "Saving wireless mode...", "Enregistrement du mode sans fil..."),
                                            "/api/carplay/mode", "extra=" + modelData.val
                                        );
                                    }
                                }
                            }
                        }
                    }

                    Rectangle {
                        anchors.bottom: parent.bottom; anchors.left: parent.left; anchors.right: parent.right
                        anchors.leftMargin: 32; anchors.rightMargin: 32
                        height: 1; color: cDivider
                    }
                }

                // Row 3: Auto-Confirm Safety Disclaimer on boot
                Rectangle {
                    width: parent.width; height: 90
                    color: rowConfMa.pressed ? cRowPressed : "transparent"

                    Column {
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.left: parent.left; anchors.leftMargin: 36
                        anchors.right: confSwitch.left; anchors.rightMargin: 24
                        spacing: 4

                        Text {
                            text: tr("Salta avviso sicurezza al boot", "Auto-confirm safety disclaimer", "Confirmation auto de l'avertissement")
                            color: cTextStrong
                            font.family: "HKMC_FONT_R"
                            font.pixelSize: 32
                        }
                        Text {
                            text: confirmSkipEnabled
                                  ? tr("Attivo — conferma automaticamente il profilo all'avvio", "Enabled — automatically confirms driver profile on boot", "Activé — confirme automatiquement le profil conducteur au démarrage")
                                  : tr("Disattivo — mostra la schermata Confirm originale all'avvio", "Disabled — shows stock Confirm screen on boot", "Désactivé — affiche l'écran Confirmer d'origine au démarrage")
                            color: confirmSkipEnabled ? cAccent : cTextSub
                            font.family: "HKMC_FONT_R"
                            font.pixelSize: 21
                            elide: Text.ElideRight
                            width: parent.width
                        }
                    }

                    Rectangle {
                        id: confSwitch
                        anchors.right: parent.right; anchors.rightMargin: 36
                        anchors.verticalCenter: parent.verticalCenter
                        width: 104; height: 50; radius: 25
                        color: confirmSkipEnabled ? cAccent : cSwitchOff

                        Rectangle {
                            width: 40; height: 40; radius: 20
                            y: 5
                            x: confirmSkipEnabled ? 59 : 5
                            color: "#FFFFFF"
                            Behavior on x { NumberAnimation { duration: 150 } }
                        }
                    }

                    Rectangle {
                        anchors.bottom: parent.bottom; anchors.left: parent.left; anchors.right: parent.right
                        anchors.leftMargin: 32; anchors.rightMargin: 32
                        height: 1; color: cDivider
                    }

                    MouseArea {
                        id: rowConfMa; anchors.fill: parent
                        onClicked: {
                            playBeep();
                            if (confirmSkipEnabled) {
                                runAction(
                                    tr("Disattivazione auto-conferma...", "Disabling auto-confirm...", "Désactivation de la confirmation auto..."),
                                    "/api/confirm/disable", "", null,
                                    tr("Auto-conferma disattivata (avviso originale ripristinato).", "Auto-confirm disabled (stock disclaimer restored).", "Confirmation auto désactivée (avertissement d'origine rétabli).")
                                );
                            } else {
                                runAction(
                                    tr("Attivazione auto-conferma...", "Enabling auto-confirm...", "Activation de la confirmation auto..."),
                                    "/api/confirm/enable", "", null,
                                    tr("Auto-conferma attivata per ogni avvio!", "Auto-confirm enabled for every boot!", "Confirmation auto activée à chaque démarrage !")
                                );
                            }
                        }
                    }
                }

                // Row 4: Block OTA Updates (keeps Bluelink & SOS working)
                Rectangle {
                    width: parent.width; height: 90
                    color: rowOtaMa.pressed ? cRowPressed : "transparent"

                    Column {
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.left: parent.left; anchors.leftMargin: 36
                        anchors.right: otaSwitch.left; anchors.rightMargin: 24
                        spacing: 3

                        Text {
                            text: tr("Blocca aggiornamenti OTA", "Block OTA Updates", "Bloquer les mises à jour OTA")
                            color: cTextStrong
                            font.family: "HKMC_FONT_R"
                            font.pixelSize: 30
                        }
                        Text {
                            text: otaEnabled
                                  ? (tr("Blocco attivo (client: ", "Blocked (client: ", "Bloquées (client : ") + otaClientState + tr(") — Bluelink e SOS invariati", ") — Bluelink & SOS unaffected", ") — Bluelink et SOS non affectés"))
                                  : tr("Consenti OTA — Bluelink non viene mai toccato", "OTA allowed — Bluelink & SOS are never touched", "OTA autorisées — Bluelink et SOS ne sont jamais modifiés")
                            color: otaEnabled ? cTeal : cTextSub
                            font.family: "HKMC_FONT_R"
                            font.pixelSize: 20
                            elide: Text.ElideRight
                            width: parent.width
                        }
                    }

                    Rectangle {
                        id: otaSwitch
                        anchors.right: parent.right; anchors.rightMargin: 36
                        anchors.verticalCenter: parent.verticalCenter
                        width: 104; height: 50; radius: 25
                        color: otaEnabled ? cAccent : cSwitchOff

                        Rectangle {
                            width: 40; height: 40; radius: 20
                            y: 5
                            x: otaEnabled ? 59 : 5
                            color: "#FFFFFF"
                            Behavior on x { NumberAnimation { duration: 150 } }
                        }
                    }

                    Rectangle {
                        anchors.bottom: parent.bottom; anchors.left: parent.left; anchors.right: parent.right
                        anchors.leftMargin: 32; anchors.rightMargin: 32
                        height: 1; color: cDivider
                    }

                    MouseArea {
                        id: rowOtaMa; anchors.fill: parent
                        onClicked: {
                            playBeep();
                            if (otaEnabled) {
                                runAction(
                                    tr("Disattivazione blocco OTA...", "Disabling OTA block...", "Désactivation du blocage OTA..."),
                                    "/api/ota/disable", "", null,
                                    tr("Blocco OTA disattivato.", "OTA guard disabled.", "Blocage OTA désactivé.")
                                );
                            } else {
                                runAction(
                                    tr("Attivazione blocco OTA...", "Enabling OTA block...", "Activation du blocage OTA..."),
                                    "/api/ota/enable", "", null,
                                    tr("Aggiornamenti OTA bloccati (Bluelink e SOS restano attivi).", "OTA updates blocked (Bluelink & SOS unaffected).", "Mises à jour OTA bloquées (Bluelink et SOS non affectés).")
                                );
                            }
                        }
                    }
                }

                // Row 5: SSH Access
                Rectangle {
                    width: parent.width; height: 90
                    color: rowSshMa.pressed ? cRowPressed : "transparent"

                    Column {
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.left: parent.left; anchors.leftMargin: 36
                        anchors.right: sshSwitch.left; anchors.rightMargin: 24
                        spacing: 4

                        Text {
                            text: tr("Accesso SSH (Dropbear :", "SSH Access (Dropbear :", "Accès SSH (Dropbear :") + sshPort + ")"
                            color: cTextStrong
                            font.family: "HKMC_FONT_R"
                            font.pixelSize: 32
                        }
                        Text {
                            text: sshRunning
                                  ? ((wifiIpv4.length > 0 || sshIp.length > 0)
                                     ? ("ssh -p " + sshPort + " sinon@" + (wifiIpv4.length > 0 ? wifiIpv4 : sshIp))
                                     : tr("SSH attivo (:2222) — collega Wi-Fi o avvia CarPlay AP per ottenere l'IP", "SSH running (:2222) — join Wi-Fi or start CarPlay AP for an IP", "SSH actif (:2222) — rejoignez un Wi-Fi ou lancez l'AP CarPlay pour une IP"))
                                  : tr("Server SSH spento — funziona anche insieme a CarPlay AP", "SSH server stopped — also works alongside CarPlay AP", "Serveur SSH arrêté — fonctionne aussi avec l'AP CarPlay")
                            color: sshRunning ? cAccent : cTextSub
                            font.family: sshRunning ? "HKMC_FONT_B" : "HKMC_FONT_R"
                            font.pixelSize: 22
                            elide: Text.ElideRight
                            width: parent.width
                        }
                    }

                    Rectangle {
                        id: sshSwitch
                        anchors.right: parent.right; anchors.rightMargin: 36
                        anchors.verticalCenter: parent.verticalCenter
                        width: 104; height: 50; radius: 25
                        color: sshRunning ? cAccent : cSwitchOff

                        Rectangle {
                            width: 40; height: 40; radius: 20
                            y: 5
                            x: sshRunning ? 59 : 5
                            color: "#FFFFFF"
                            Behavior on x { NumberAnimation { duration: 150 } }
                        }
                    }

                    Rectangle {
                        anchors.bottom: parent.bottom; anchors.left: parent.left; anchors.right: parent.right
                        anchors.leftMargin: 32; anchors.rightMargin: 32
                        height: 1; color: cDivider
                    }

                    MouseArea {
                        id: rowSshMa; anchors.fill: parent
                        onClicked: {
                            playBeep();
                            if (sshRunning) {
                                runAction(
                                    tr("Arresto Dropbear SSH...", "Stopping Dropbear SSH...", "Arrêt de Dropbear SSH..."),
                                    "/api/ssh/disable", "", null,
                                    tr("Dropbear SSH disattivato.", "Dropbear SSH disabled.", "Dropbear SSH désactivé.")
                                );
                            } else {
                                runAction(
                                    tr("Avvio Dropbear SSH...", "Starting Dropbear SSH...", "Démarrage de Dropbear SSH..."),
                                    "/api/ssh/enable", "", null,
                                    tr("Dropbear SSH attivo sulla porta 2222.", "Dropbear SSH enabled on port 2222.", "Dropbear SSH activé sur le port 2222.")
                                );
                            }
                        }
                    }
                }

                // Row 6: Quick link to Wi-Fi Networks
                Rectangle {
                    width: parent.width; height: 90
                    color: rowWifiMa.pressed ? cRowPressed : "transparent"

                    Column {
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.left: parent.left; anchors.leftMargin: 36
                        anchors.right: wifiArrow.left; anchors.rightMargin: 24
                        spacing: 4

                        Text {
                            text: tr("Connessioni Wi-Fi", "Wi-Fi Connections", "Connexions Wi-Fi")
                            color: cTextStrong
                            font.family: "HKMC_FONT_R"
                            font.pixelSize: 32
                        }
                        Text {
                            text: wifiConnected
                                  ? (wifiSsid + "  ·  " + wifiModeLabel() + (wifiIpv4 ? ("  ·  " + wifiIpv4) : ""))
                                  : tr("Nessuna rete connessa — tocca per cercare reti Wi-Fi", "Not connected — tap to scan Wi-Fi networks", "Non connecté — touchez pour scanner les réseaux Wi-Fi")
                            color: cTextSub
                            font.family: "HKMC_FONT_R"
                            font.pixelSize: 22
                            elide: Text.ElideRight
                            width: parent.width
                        }
                    }

                    Text {
                        id: wifiArrow
                        anchors.right: parent.right; anchors.rightMargin: 42
                        anchors.verticalCenter: parent.verticalCenter
                        text: ">"
                        color: cTextSub
                        font.family: "HKMC_FONT_B"
                        font.pixelSize: 32
                    }

                    MouseArea {
                        id: rowWifiMa; anchors.fill: parent
                        onClicked: {
                            playBeep();
                            appRoot.currentTab = 3;
                            fetchSavedWifi();
                            scanWifi();
                        }
                    }
                }
                }
            }

            Rectangle {
                x: 950; y: 0; width: 1; height: parent.height
                color: cDivider
            }

            // Right Contextual Info Panel
            Item {
                x: 951; y: 0; width: 589; height: parent.height

                Column {
                    anchors.top: parent.top; anchors.topMargin: 22
                    anchors.left: parent.left; anchors.leftMargin: 36
                    anchors.right: parent.right; anchors.rightMargin: 36
                    spacing: 14
                    Row {
                        width: parent.width
                        spacing: 20

                        Rectangle {
                            width: 92; height: 92; radius: 20
                            color: cCardBg
                            border.color: cDividerStrong
                            border.width: 1

                            Row {
                                anchors.centerIn: parent
                                spacing: 7
                                Repeater {
                                    model: 4
                                    delegate: Rectangle {
                                        width: 12
                                        height: 15 + index * 11
                                        radius: 3
                                        anchors.bottom: parent.bottom
                                        color: (wifiConnected && wifiBars > index) ? cAccent : cSwitchOff
                                    }
                                }
                            }
                        }

                        Column {
                            width: parent.width - 112
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 4

                            Text {
                                text: wifiConnected ? wifiSsid : tr("Wi-Fi disconnesso", "Wi-Fi disconnected", "Wi-Fi déconnecté")
                                color: cTextStrong
                                font.family: "HKMC_FONT_B"
                                font.pixelSize: 30
                                elide: Text.ElideRight
                                width: parent.width
                            }
                            Text {
                                text: wifiModeLabel()
                                color: wifiConnected ? cAccent : cTextSub
                                font.family: "HKMC_FONT_R"
                                font.pixelSize: 24
                            }
                            Text {
                                text: wifiIpv4 ? ("IP: " + wifiIpv4) : tr("Nessun indirizzo IP", "No IP address", "Aucune adresse IP")
                                color: cTextSub
                                font.family: "HKMC_FONT_R"
                                font.pixelSize: 22
                            }
                        }
                    }

                    Text {
                        width: parent.width
                        text: tr(
                            "SSH funziona anche con CarPlay AP attivo. Metti in pausa CarPlay per collegarti ad altri Wi-Fi senza riavvio.",
                            "SSH works alongside CarPlay AP. Pause CarPlay to join another Wi-Fi network without rebooting.",
                            "SSH fonctionne avec l'AP CarPlay. Mettez CarPlay en pause pour rejoindre un autre réseau Wi-Fi sans redémarrer."
                        )
                        color: cText
                        font.family: "HKMC_FONT_R"
                        font.pixelSize: 21
                        lineHeight: 1.2
                        wrapMode: Text.WordWrap
                    }

                    // addioCable Cluster/HUD TBT Filter quick status & live toggle
                    Rectangle {
                        visible: cpInstalled
                        width: parent.width; height: 76; radius: 14
                        color: cCardBg
                        border.color: cpHudshimEnabled ? cAccent : cDividerStrong
                        border.width: 1

                        Column {
                            anchors.left: parent.left; anchors.leftMargin: 18
                            anchors.right: hudBtn.left; anchors.rightMargin: 12
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 2
                            Text {
                                text: tr("Filtro TBT Cluster/HUD", "Cluster/HUD TBT Filter", "Filtre TBT combiné/HUD")
                                color: cTextStrong
                                font.family: "HKMC_FONT_B"; font.pixelSize: 22
                            }
                            Text {
                                text: cpHudshimEnabled
                                      ? (cpHudshimLoaded ? tr("Attivo (libhudshim caricato)", "Active (libhudshim loaded)", "Actif (libhudshim chargé)") : tr("Abilitato al prossimo avvio", "Enabled on next boot", "Activé au prochain démarrage"))
                                      : tr("Pass-through (bussola stock)", "Pass-through (stock compass)", "Pass-through (boussole d'origine)")
                                color: cTextSub
                                font.family: "HKMC_FONT_R"; font.pixelSize: 19
                                elide: Text.ElideRight; width: parent.width
                            }
                        }

                        Rectangle {
                            id: hudBtn
                            anchors.right: parent.right; anchors.rightMargin: 14
                            anchors.verticalCenter: parent.verticalCenter
                            width: 112; height: 50; radius: 10
                            color: hudMa.pressed ? cBtnPressed : (cpHudshimEnabled ? cAccent : cBtnBg)
                            border.color: cpHudshimEnabled ? cAccent : cBtnBorder
                            border.width: 1
                            Text {
                                anchors.centerIn: parent
                                text: cpHudshimEnabled ? "ON" : "OFF"
                                color: cpHudshimEnabled ? "#FFFFFF" : cText
                                font.family: "HKMC_FONT_B"; font.pixelSize: 22
                            }
                            MouseArea {
                                id: hudMa; anchors.fill: parent
                                onClicked: {
                                    playBeep();
                                    if (cpHudshimEnabled) {
                                        runAction(
                                            tr("Disattivazione filtro TBT...", "Disabling TBT filter...", "Désactivation du filtre TBT..."),
                                            "/api/carplay/hudshim-off", "", null,
                                            tr("Filtro TBT Cluster/HUD disattivato (pass-through live).", "Cluster/HUD TBT filter disabled (live pass-through).", "Filtre TBT combiné/HUD désactivé (pass-through à chaud).")
                                        );
                                    } else {
                                        runAction(
                                            tr("Attivazione filtro TBT...", "Enabling TBT filter...", "Activation du filtre TBT..."),
                                            "/api/carplay/hudshim-on", "", null,
                                            tr("Filtro TBT Cluster/HUD attivato.", "Cluster/HUD TBT filter enabled.", "Filtre TBT combiné/HUD activé.")
                                        );
                                    }
                                }
                            }
                        }
                    }
                }

                Row {
                    anchors.left: parent.left; anchors.leftMargin: 36
                    anchors.right: parent.right; anchors.rightMargin: 36
                    anchors.bottom: parent.bottom; anchors.bottomMargin: 28
                    spacing: 14

                    Rectangle {
                        width: (parent.width - 14) / 2; height: 68; radius: 14
                        color: detQMa.pressed ? cBtnPressed : cBtnBg
                        border.color: detQMa.pressed ? cAccent : cBtnBorder
                        border.width: 1
                        Text {
                            anchors.centerIn: parent
                            text: tr("Dettagli Wi-Fi", "Wi-Fi Details", "Détails Wi-Fi")
                            color: detQMa.pressed ? cAccent : cText
                            font.family: "HKMC_FONT_R"
                            font.pixelSize: 26
                        }
                        MouseArea {
                            id: detQMa; anchors.fill: parent
                            onClicked: { playBeep(); appRoot.currentTab = 2; fetchStatus(); }
                        }
                    }

                    Rectangle {
                        width: (parent.width - 14) / 2; height: 68; radius: 14
                        color: refQMa.pressed ? cBtnPressed : cBtnBg
                        border.color: refQMa.pressed ? cAccent : cBtnBorder
                        border.width: 1
                        Text {
                            anchors.centerIn: parent
                            text: tr("Aggiorna stato", "Refresh", "Actualiser")
                            color: refQMa.pressed ? cAccent : cText
                            font.family: "HKMC_FONT_R"
                            font.pixelSize: 26
                        }
                        MouseArea {
                            id: refQMa; anchors.fill: parent
                            onClicked: { playBeep(); fetchStatus(); showToast(tr("Stato aggiornato.", "Status refreshed.", "État actualisé."), false); }
                        }
                    }
                }
            }
        }

        // =====================================================================
        // TAB 1: VEHICLE & CONTROLS (Pre-conditioning, Remote Seats, Star, Status Bar)
        // =====================================================================
        Item {
            visible: appRoot.currentTab === 1
            anchors.fill: parent

            Flickable {
                x: 0; y: 0; width: 950; height: parent.height
                contentWidth: width
                contentHeight: tab1Col.height
                clip: true
                boundsBehavior: Flickable.StopAtBounds

                Column {
                    id: tab1Col
                    width: 950

                    // Row 1: Manual Battery Pre-conditioning
                    Rectangle {
                        width: parent.width; height: 112
                        color: rowPcMa.pressed ? cRowPressed : "transparent"

                        Column {
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.left: parent.left; anchors.leftMargin: 36
                            anchors.right: pcSwitch.left; anchors.rightMargin: 24
                            spacing: 4

                            Text {
                                text: tr("Precondizionamento batteria manuale", "Manual Battery Pre-conditioning", "Préconditionnement manuel batterie")
                                color: cTextStrong
                                font.family: "HKMC_FONT_R"
                                font.pixelSize: 31
                            }
                            Text {
                                text: precondRunning
                                      ? (tr("ATTIVO · ", "ACTIVE · ", "ACTIF · ") + Math.floor(precondElapsed / 60) + " / " + Math.floor(precondMax / 60) + tr(" min — invio frame CAN 0x4ED/0x0C7", " min — sending CAN 0x4ED/0x0C7", " min — envoi CAN 0x4ED/0x0C7"))
                                      : tr("Spento — avvia riscaldamento batteria senza destinazione navigatore", "Off — trigger battery heating without setting a nav charger", "Désactivé — chauffe la batterie sans borne de recharge dans la navigation")
                                color: precondRunning ? cWarn : cTextSub
                                font.family: precondRunning ? "HKMC_FONT_B" : "HKMC_FONT_R"
                                font.pixelSize: 21
                                elide: Text.ElideRight
                                width: parent.width
                            }
                        }

                        Rectangle {
                            id: pcSwitch
                            anchors.right: parent.right; anchors.rightMargin: 36
                            anchors.verticalCenter: parent.verticalCenter
                            width: 104; height: 50; radius: 25
                            color: precondRunning ? cWarn : cSwitchOff

                            Rectangle {
                                width: 40; height: 40; radius: 20
                                y: 5
                                x: precondRunning ? 59 : 5
                                color: "#FFFFFF"
                                Behavior on x { NumberAnimation { duration: 150 } }
                            }
                        }

                        Rectangle {
                            anchors.bottom: parent.bottom; anchors.left: parent.left; anchors.right: parent.right
                            anchors.leftMargin: 32; anchors.rightMargin: 32
                            height: 1; color: cDivider
                        }

                        MouseArea {
                            id: rowPcMa; anchors.fill: parent
                            onClicked: {
                                playBeep();
                                if (precondRunning) {
                                    runAction(
                                        tr("Arresto precondizionamento...", "Stopping pre-conditioning...", "Arrêt du préconditionnement..."),
                                        "/api/precond/stop", "", null,
                                        tr("Precondizionamento batteria arrestato.", "Battery pre-conditioning stopped.", "Préconditionnement batterie arrêté.")
                                    );
                                } else {
                                    runAction(
                                        tr("Avvio precondizionamento...", "Requesting pre-conditioning...", "Demande de préconditionnement..."),
                                        "/api/precond/start", "", null,
                                        tr("Precondizionamento richiesto (avvio in ~1 min se < 21 C).", "Pre-conditioning requested (starts in ~1 min if < 21 C).", "Préconditionnement demandé (début dans ~1 min si < 21 C).")
                                    );
                                }
                            }
                        }
                    }

                    // Row 2: Bluelink Remote Climate — Auto-Heat Front Seats
                    Rectangle {
                        width: parent.width; height: 112
                        color: "transparent"

                        Column {
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.left: parent.left; anchors.leftMargin: 36
                            anchors.right: rcSegRow.left; anchors.rightMargin: 16
                            spacing: 4

                            Text {
                                text: tr("Clima remoto: sedili anteriori", "Remote Climate: Front Seats", "Clim à distance : sièges avant")
                                color: cTextStrong
                                font.family: "HKMC_FONT_R"
                                font.pixelSize: 30
                            }
                            Text {
                                text: rcSeats !== "off"
                                      ? (tr("Accende sedili (livello ", "Auto-heats front seats (level ", "Chauffe auto des sièges avant (niveau ") + seatLevelLabel(rcSeats) + tr(") con Bluelink a freddo", ") on cold Bluelink start", ") au démarrage Bluelink à froid"))
                                      : tr("Off — lascia invariato il clima remoto Bluelink", "Off — leave Bluelink remote climate stock", "Désactivé — clim à distance Bluelink d'origine")
                                color: rcSeats !== "off" ? cAccent : cTextSub
                                font.family: "HKMC_FONT_R"
                                font.pixelSize: 20
                                elide: Text.ElideRight
                                width: parent.width
                            }
                        }

                        Row {
                            id: rcSegRow
                            anchors.right: parent.right; anchors.rightMargin: 32
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 8

                            Repeater {
                                model: [
                                    { val: "off", label: "Off" },
                                    { val: "6",   label: tr("Basso", "Low", "Bas") },
                                    { val: "7",   label: tr("Medio", "Med", "Moy.") },
                                    { val: "8",   label: tr("Alto", "High", "Haut") }
                                ]
                                delegate: Rectangle {
                                    width: 84; height: 56; radius: 12
                                    property bool sel: appRoot.rcSeats === modelData.val
                                    color: sel ? cAccent : (rcLvlMa.pressed ? cBtnPressed : cBtnBg)
                                    border.color: sel ? cAccent : cBtnBorder
                                    border.width: 1
                                    Text {
                                        anchors.centerIn: parent
                                        text: modelData.label
                                        color: parent.sel ? "#FFFFFF" : cText
                                        font.family: parent.sel ? "HKMC_FONT_B" : "HKMC_FONT_R"
                                        font.pixelSize: 22
                                    }
                                    MouseArea {
                                        id: rcLvlMa; anchors.fill: parent
                                        onClicked: {
                                            playBeep();
                                            runAction(
                                                tr("Aggiornamento sedili clima remoto...", "Updating remote seat heating...", "Mise à jour du chauffage des sièges..."),
                                                "/api/rclimate/seats", "extra=" + modelData.val
                                            );
                                        }
                                    }
                                }
                            }
                        }

                        Rectangle {
                            anchors.bottom: parent.bottom; anchors.left: parent.left; anchors.right: parent.right
                            anchors.leftMargin: 32; anchors.rightMargin: 32
                            height: 1; color: cDivider
                        }
                    }

                    // Row 3: Remote Climate DLT Logging Toggle
                    Rectangle {
                        width: parent.width; height: 92
                        color: rowRcLogMa.pressed ? cRowPressed : "transparent"

                        Column {
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.left: parent.left; anchors.leftMargin: 36
                            anchors.right: rcLogSwitch.left; anchors.rightMargin: 24
                            spacing: 3

                            Text {
                                text: tr("Log clima remoto Bluelink", "Bluelink Remote Climate Log", "Log clim à distance Bluelink")
                                color: cTextStrong
                                font.family: "HKMC_FONT_R"
                                font.pixelSize: 29
                            }
                            Text {
                                text: rcLogEnabled
                                      ? tr("Attivo — registra richieste TmsRemoteApp e frame 0x4A2 in remote-climate.log", "Active — logs TmsRemoteApp requests & 0x4A2 frames in remote-climate.log", "Actif — enregistre requêtes TmsRemoteApp et trames 0x4A2 dans remote-climate.log")
                                      : tr("Spento — attiva per diagnosticare avvii clima remoto da Bluelink", "Off — enable to inspect Bluelink remote climate events", "Désactivé — activez pour analyser les événements de clim à distance Bluelink")
                                color: cTextSub
                                font.family: "HKMC_FONT_R"
                                font.pixelSize: 20
                                elide: Text.ElideRight
                                width: parent.width
                            }
                        }

                        Rectangle {
                            id: rcLogSwitch
                            anchors.right: parent.right; anchors.rightMargin: 36
                            anchors.verticalCenter: parent.verticalCenter
                            width: 104; height: 50; radius: 25
                            color: rcLogEnabled ? cAccent : cSwitchOff

                            Rectangle {
                                width: 40; height: 40; radius: 20
                                y: 5
                                x: rcLogEnabled ? 59 : 5
                                color: "#FFFFFF"
                                Behavior on x { NumberAnimation { duration: 150 } }
                            }
                        }

                        Rectangle {
                            anchors.bottom: parent.bottom; anchors.left: parent.left; anchors.right: parent.right
                            anchors.leftMargin: 32; anchors.rightMargin: 32
                            height: 1; color: cDivider
                        }

                        MouseArea {
                            id: rowRcLogMa; anchors.fill: parent
                            onClicked: {
                                playBeep();
                                runAction(
                                    tr("Aggiornamento log clima remoto...", "Updating remote climate log...", "Mise à jour du log clim à distance..."),
                                    "/api/rclimate/log", "extra=" + (rcLogEnabled ? "off" : "on")
                                );
                            }
                        }
                    }

                    // Row 4: Physical Star Button Remap
                    Rectangle {
                        width: parent.width; height: 112
                        color: "transparent"

                        Column {
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.left: parent.left; anchors.leftMargin: 36
                            anchors.right: starSegRow.left; anchors.rightMargin: 16
                            spacing: 4

                            Text {
                                text: tr("Tasto fisico Stella (★)", "Physical Star (★) Button", "Bouton physique Étoile (★)")
                                color: cTextStrong
                                font.family: "HKMC_FONT_R"
                                font.pixelSize: 30
                            }
                            Text {
                                text: starKeyMode === "control"
                                      ? tr("Apre IONIQ Control (imposta ★ su Home nelle Impostazioni auto)", "Opens IONIQ Control (set ★ to Home in car Settings)", "Ouvre IONIQ Control (réglez ★ sur Accueil dans les Paramètres du véhicule)")
                                      : (starKeyMode === "precond"
                                         ? tr("Avvia / ferma precondizionamento batteria con notifica nativa", "Toggles battery pre-conditioning with native pop-up", "Active/arrête le préconditionnement batterie avec notification native")
                                         : tr("Off — solo azione configurata nelle impostazioni Hyundai", "Off — stock Hyundai setting only", "Désactivé — réglage Hyundai d'origine uniquement"))
                                color: starKeyMode !== "off" ? cAccent : cTextSub
                                font.family: "HKMC_FONT_R"
                                font.pixelSize: 20
                                elide: Text.ElideRight
                                width: parent.width
                            }
                        }

                        Row {
                            id: starSegRow
                            anchors.right: parent.right; anchors.rightMargin: 32
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 8

                            Repeater {
                                model: [
                                    { val: "off",     label: "Off",      w: 84 },
                                    { val: "control", label: "App",      w: 108 },
                                    { val: "precond", label: tr("Precond.", "Pre-cond.", "Précond."), w: 132 }
                                ]
                                delegate: Rectangle {
                                    width: modelData.w; height: 56; radius: 12
                                    property bool sel: appRoot.starKeyMode === modelData.val
                                    color: sel ? cAccent : (starMa.pressed ? cBtnPressed : cBtnBg)
                                    border.color: sel ? cAccent : cBtnBorder
                                    border.width: 1
                                    Text {
                                        anchors.centerIn: parent
                                        text: modelData.label
                                        color: parent.sel ? "#FFFFFF" : cText
                                        font.family: parent.sel ? "HKMC_FONT_B" : "HKMC_FONT_R"
                                        font.pixelSize: 22
                                    }
                                    MouseArea {
                                        id: starMa; anchors.fill: parent
                                        onClicked: {
                                            playBeep();
                                            runAction(
                                                tr("Configurazione tasto Stella...", "Configuring Star button...", "Configuration du bouton Étoile..."),
                                                "/api/starkey/mode", "extra=" + modelData.val
                                            );
                                        }
                                    }
                                }
                            }
                        }

                        Rectangle {
                            anchors.bottom: parent.bottom; anchors.left: parent.left; anchors.right: parent.right
                            anchors.leftMargin: 32; anchors.rightMargin: 32
                            height: 1; color: cDivider
                        }
                    }

                    // Row 5: Top Status Bar Quick-Action Buttons
                    Rectangle {
                        width: parent.width; height: 112
                        color: rowSbMa.pressed ? cRowPressed : "transparent"

                        Column {
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.left: parent.left; anchors.leftMargin: 36
                            anchors.right: sbSwitch.left; anchors.rightMargin: 24
                            spacing: 4

                            Text {
                                text: tr("Pulsanti rapidi barra di stato", "Status Bar Quick Buttons", "Raccourcis de la barre d'état")
                                color: cTextStrong
                                font.family: "HKMC_FONT_R"
                                font.pixelSize: 30
                            }
                            Text {
                                text: statusBarEnabled
                                      ? (statusBarBound
                                         ? tr("Attivo — icone CarPlay e Batteria visibili nella barra superiore", "Active — CarPlay & Battery icons bound in top status bar", "Actif — icônes CarPlay et Batterie montées dans la barre d'état supérieure")
                                         : tr("Abilitato — visibile al prossimo avvio o ricarica schermata", "Enabled — active on next app launch or reboot", "Activé — actif au prochain lancement d'app ou redémarrage"))
                                      : tr("Disattivo — barra di stato Hyundai originale", "Disabled — stock Hyundai status bar", "Désactivé — barre d'état Hyundai d'origine")
                                color: statusBarEnabled ? cAccent : cTextSub
                                font.family: "HKMC_FONT_R"
                                font.pixelSize: 20
                                elide: Text.ElideRight
                                width: parent.width
                            }
                        }

                        Rectangle {
                            id: sbSwitch
                            anchors.right: parent.right; anchors.rightMargin: 36
                            anchors.verticalCenter: parent.verticalCenter
                            width: 104; height: 50; radius: 25
                            color: statusBarEnabled ? cAccent : cSwitchOff

                            Rectangle {
                                width: 40; height: 40; radius: 20
                                y: 5
                                x: statusBarEnabled ? 59 : 5
                                color: "#FFFFFF"
                                Behavior on x { NumberAnimation { duration: 150 } }
                            }
                        }

                        Rectangle {
                            anchors.bottom: parent.bottom; anchors.left: parent.left; anchors.right: parent.right
                            anchors.leftMargin: 32; anchors.rightMargin: 32
                            height: 1; color: cDivider
                        }

                        MouseArea {
                            id: rowSbMa; anchors.fill: parent
                            onClicked: {
                                playBeep();
                                if (statusBarEnabled) {
                                    runAction(
                                        tr("Ripristino barra originale...", "Restoring stock status bar...", "Rétablissement de la barre d'état d'origine..."),
                                        "/api/statusbar/disable", ""
                                    );
                                } else {
                                    runAction(
                                        tr("Attivazione pulsanti barra...", "Enabling status bar buttons...", "Activation des raccourcis de la barre d'état..."),
                                        "/api/statusbar/enable", ""
                                    );
                                }
                            }
                        }
                    }

                    // Row 6: EU UNECE Speed Limit Info on Ignition (SLI)
                    Rectangle {
                        width: parent.width; height: 112
                        color: "transparent"

                        Column {
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.left: parent.left; anchors.leftMargin: 36
                            anchors.right: sliSegRow.left; anchors.rightMargin: 16
                            spacing: 4

                            Text {
                                text: tr("Info Limite Velocita (SLI) all'avvio", "Speed Limit Info (SLI) on Ignition", "Limite de vitesse (SLI) au contact")
                                color: cTextStrong
                                font.family: "HKMC_FONT_R"
                                font.pixelSize: 29
                            }
                            Text {
                                text: sliMode === "can4ae"
                                      ? (tr("CAN 0x04AE + OEM (1 impulso ad ogni accensione · ultimo: ", "CAN 0x04AE + OEM (1-shot per ignition · last: ", "CAN 0x04AE + OEM (1 envoi par contact · dernier : ") + sliLastEvent + ")")
                                      : (sliMode === "oem"
                                         ? (tr("OEM D-Bus vrSetISLA (1 impulso ad ogni accensione · ultimo: ", "OEM D-Bus vrSetISLA (1-shot per ignition · last: ", "OEM D-Bus vrSetISLA (1 envoi par contact · dernier : ") + sliLastEvent + ")")
                                         : tr("Off — avviso acustico limite velocita EU UNECE di serie", "Off — stock EU UNECE speed limit warning on startup", "Désactivé — alerte de vitesse UE d'origine"))
                                color: sliMode !== "off" ? cAccent : cTextSub
                                font.family: "HKMC_FONT_R"
                                font.pixelSize: 19
                                elide: Text.ElideRight
                                width: parent.width
                            }
                        }

                        Row {
                            id: sliSegRow
                            anchors.right: parent.right; anchors.rightMargin: 32
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 8

                            Repeater {
                                model: [
                                    { val: "off",    label: "Off",     w: 76 },
                                    { val: "oem",    label: "OEM",     w: 88 },
                                    { val: "can4ae", label: "CAN 4AE", w: 122 }
                                ]
                                delegate: Rectangle {
                                    width: modelData.w; height: 56; radius: 12
                                    property bool sel: appRoot.sliMode === modelData.val
                                    color: sel ? cAccent : (sliMa.pressed ? cBtnPressed : cBtnBg)
                                    border.color: sel ? cAccent : cBtnBorder
                                    border.width: 1
                                    Text {
                                        anchors.centerIn: parent
                                        text: modelData.label
                                        color: parent.sel ? "#FFFFFF" : cText
                                        font.family: parent.sel ? "HKMC_FONT_B" : "HKMC_FONT_R"
                                        font.pixelSize: 21
                                    }
                                    MouseArea {
                                        id: sliMa; anchors.fill: parent
                                        onClicked: {
                                            playBeep();
                                            runAction(
                                                tr("Configurazione SLI...", "Configuring SLI mode...", "Configuration du SLI..."),
                                                "/api/sli/mode", "extra=" + modelData.val
                                            );
                                        }
                                    }
                                }
                            }

                            Rectangle {
                                width: 84; height: 56; radius: 12
                                color: sliTestMa.pressed ? cBtnPressed : cBtnBg
                                border.color: sliTestMa.pressed ? cAccent : cBtnBorder
                                border.width: 1
                                Text {
                                    anchors.centerIn: parent
                                    text: tr("Test", "Test", "Test")
                                    color: sliTestMa.pressed ? cAccent : cText
                                    font.family: "HKMC_FONT_R"
                                    font.pixelSize: 21
                                }
                                MouseArea {
                                    id: sliTestMa; anchors.fill: parent
                                    onClicked: {
                                        playBeep();
                                        runAction(
                                            tr("Invio comando SLI...", "Sending SLI pulse...", "Envoi de la commande SLI..."),
                                            "/api/sli/trigger", ""
                                        );
                                    }
                                }
                            }
                        }
                    }
                }
            }

            Rectangle {
                x: 950; y: 0; width: 1; height: parent.height
                color: cDivider
            }

            // Right Contextual Info & Quick Actions Panel
            Item {
                x: 951; y: 0; width: 589; height: parent.height

                Column {
                    anchors.top: parent.top; anchors.topMargin: 18
                    anchors.left: parent.left; anchors.leftMargin: 32
                    anchors.right: parent.right; anchors.rightMargin: 32
                    spacing: 12

                    Text {
                        text: tr("Stato servizi veicolo", "Vehicle Services Status", "État des services véhicule")
                        color: cTextStrong
                        font.family: "HKMC_FONT_B"
                        font.pixelSize: 26
                    }

                    Rectangle {
                        width: parent.width; height: 266; radius: 14
                        color: cCardBg
                        border.color: cDividerStrong
                        border.width: 1

                        Column {
                            anchors.fill: parent
                            anchors.leftMargin: 18; anchors.rightMargin: 18
                            anchors.topMargin: 13; anchors.bottomMargin: 13
                            spacing: 6

                            Repeater {
                                model: [
                                    { k: tr("Precondizionamento", "Pre-conditioning", "Préconditionnement"), v: precondRunning ? (tr("ATTIVO (", "ACTIVE (", "ACTIF (") + Math.floor(precondElapsed / 60) + "m)") : tr("Spento", "Off", "Désactivé"), hi: precondRunning },
                                    { k: tr("Sedili clima remoto", "Remote seat heat", "Sièges clim à distance"), v: seatLevelLabel(rcSeats), hi: rcSeats !== "off" },
                                    { k: tr("Tasto Stella (★)", "Star (★) button", "Bouton Étoile (★)"), v: starModeLabel(starKeyMode), hi: starKeyMode !== "off" },
                                    { k: tr("Limite Velocita (SLI)", "Speed Limit Info", "Limite vitesse (SLI)"), v: sliModeLabel(sliMode), hi: sliMode !== "off" },
                                    { k: tr("Barra di stato", "Status bar icons", "Icônes barre d'état"), v: statusBarBound ? tr("Montata (tmpfs)", "Bound (tmpfs)", "Montées (tmpfs)") : (statusBarEnabled ? tr("Armata", "Armed", "Armées") : "Off"), hi: statusBarBound },
                                    { k: tr("Blocco OTA", "OTA guard", "Blocage OTA"), v: otaEnabled ? (tr("ATTIVO (", "ON (", "ACTIF (") + otaClientState + ")") : "Off", hi: otaEnabled }
                                ]
                                delegate: Row {
                                    width: parent ? parent.width : 0
                                    Text {
                                        width: parent.width * 0.54
                                        text: modelData.k
                                        color: cTextSub
                                        font.family: "HKMC_FONT_R"; font.pixelSize: 21
                                        elide: Text.ElideRight
                                    }
                                    Text {
                                        width: parent.width * 0.46
                                        horizontalAlignment: Text.AlignRight
                                        text: modelData.v
                                        color: modelData.hi ? cAccent : cTextStrong
                                        font.family: modelData.hi ? "HKMC_FONT_B" : "HKMC_FONT_R"
                                        font.pixelSize: 21
                                        elide: Text.ElideRight
                                    }
                                }
                            }
                        }
                    }

                    Text {
                        width: parent.width
                        text: tr(
                            "Il precondizionamento invia i frame CAN 0x4ED/0x0C7 al micom (auto-stop 30 min). Richiede condizionamento batteria attivo nelle impostazioni EV e batteria < ~21 C.",
                            "Manual pre-conditioning sends CAN 0x4ED/0x0C7 frames (auto-stops after 30 min). Requires Battery conditioning mode ON in EV settings and pack < ~21 C.",
                            "Le préconditionnement manuel envoie les trames CAN 0x4ED/0x0C7 (arrêt auto après 30 min). Nécessite le mode Conditionnement batterie activé dans les réglages VE et une batterie < ~21 C."
                        )
                        color: cText
                        font.family: "HKMC_FONT_R"
                        font.pixelSize: 19
                        lineHeight: 1.18
                        wrapMode: Text.WordWrap
                    }
                }

                Row {
                    anchors.left: parent.left; anchors.leftMargin: 32
                    anchors.right: parent.right; anchors.rightMargin: 32
                    anchors.bottom: parent.bottom; anchors.bottomMargin: 22
                    spacing: 14

                    Rectangle {
                        width: (parent.width - 14) / 2; height: 64; radius: 14
                        color: cpFrontMa.pressed ? cBtnPressed : cBtnBg
                        border.color: cpFrontMa.pressed ? cAccent : cBtnBorder
                        border.width: 1
                        Text {
                            anchors.centerIn: parent
                            text: tr("Apri CarPlay", "Open CarPlay", "Ouvrir CarPlay")
                            color: cpFrontMa.pressed ? cAccent : cText
                            font.family: "HKMC_FONT_R"
                            font.pixelSize: 25
                        }
                        MouseArea {
                            id: cpFrontMa; anchors.fill: parent
                            onClicked: {
                                playBeep();
                                runAction(tr("Apertura CarPlay...", "Switching to CarPlay...", "Passage à CarPlay..."), "/api/carplay/front", "");
                            }
                        }
                    }

                    Rectangle {
                        width: (parent.width - 14) / 2; height: 64; radius: 14
                        color: popTestMa.pressed ? cBtnPressed : cBtnBg
                        border.color: popTestMa.pressed ? cAccent : cBtnBorder
                        border.width: 1
                        Text {
                            anchors.centerIn: parent
                            text: tr("Test Notifica", "Test Pop-up", "Test notification")
                            color: popTestMa.pressed ? cAccent : cText
                            font.family: "HKMC_FONT_R"
                            font.pixelSize: 25
                        }
                        MouseArea {
                            id: popTestMa; anchors.fill: parent
                            onClicked: {
                                playBeep();
                                runAction(tr("Invio notifica...", "Sending pop-up...", "Envoi de la notification..."), "/api/popup/test", "");
                            }
                        }
                    }
                }
            }
        }

        // =====================================================================
        // TAB 2: WI-FI DETAILS
        // =====================================================================
        Item {
            visible: appRoot.currentTab === 2
            anchors.fill: parent

            Column {
                anchors.fill: parent
                anchors.leftMargin: 36; anchors.rightMargin: 36
                anchors.topMargin: 18
                spacing: 0

                Item {
                    width: parent.width; height: 74

                    Text {
                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter
                        text: tr("Informazioni rete Wi-Fi (", "Wi-Fi Network Info (", "Infos réseau Wi-Fi (") + wifiIface + ")"
                        color: cTextStrong
                        font.family: "HKMC_FONT_B"
                        font.pixelSize: 32
                    }

                    Row {
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 12

                        Rectangle {
                            width: 185; height: 58; radius: 12
                            color: dRefMa.pressed ? cBtnPressed : cBtnBg
                            border.color: dRefMa.pressed ? cAccent : cBtnBorder
                            border.width: 1
                            Text {
                                anchors.centerIn: parent
                                text: tr("Aggiorna", "Refresh", "Actualiser")
                                color: dRefMa.pressed ? cAccent : cText
                                font.family: "HKMC_FONT_R"; font.pixelSize: 25
                            }
                            MouseArea {
                                id: dRefMa; anchors.fill: parent
                                onClicked: { playBeep(); fetchStatus(); showToast(tr("Dettagli Wi-Fi aggiornati.", "Wi-Fi details refreshed.", "Détails Wi-Fi actualisés."), false); }
                            }
                        }

                        Rectangle {
                            visible: wifiConnected
                            width: 250; height: 58; radius: 12
                            color: dDiscMa.pressed ? cBtnPressed : cBtnBg
                            border.color: dDiscMa.pressed ? cDanger : cBtnBorder
                            border.width: 1
                            Text {
                                anchors.centerIn: parent
                                text: wifiMode === "ap" ? tr("Spegni AP CarPlay", "Stop CarPlay AP", "Arrêter AP CarPlay") : tr("Disconnetti Wi-Fi", "Disconnect Wi-Fi", "Déconnecter Wi-Fi")
                                color: cDanger
                                font.family: "HKMC_FONT_R"; font.pixelSize: 25
                            }
                            MouseArea {
                                id: dDiscMa; anchors.fill: parent
                                onClicked: {
                                    playBeep();
                                    if (wifiMode === "ap") {
                                        runAction(tr("Arresto AP CarPlay...", "Stopping CarPlay AP...", "Arrêt de l'AP CarPlay..."), "/api/carplay/live-off", "", null, tr("AP CarPlay spento.", "CarPlay AP stopped.", "AP CarPlay arrêté."));
                                    } else {
                                        runAction(tr("Disconnessione Wi-Fi...", "Disconnecting Wi-Fi...", "Déconnexion du Wi-Fi..."), "/api/wifi/disconnect", "", null, tr("Wi-Fi disconnesso.", "Wi-Fi disconnected.", "Wi-Fi déconnecté."));
                                    }
                                }
                            }
                        }
                    }

                    Rectangle {
                        anchors.bottom: parent.bottom; anchors.left: parent.left; anchors.right: parent.right
                        height: 1; color: cDividerStrong
                    }
                }

                Grid {
                    width: parent.width
                    columns: 2
                    columnSpacing: 44
                    rowSpacing: 0

                    Repeater {
                        model: [
                            { k: tr("Rete (SSID)", "Network (SSID)", "Réseau (SSID)"), v: wifiConnected ? (wifiSsid || "-") : tr("Non connesso", "Not connected", "Non connecté"), accent: true },
                            { k: tr("Modalita", "Mode", "Mode"), v: wifiModeLabel(), accent: false },
                            { k: tr("Indirizzo IPv4", "IPv4 Address", "Adresse IPv4"), v: wifiIpv4 || tr("Nessuno", "None", "Aucune"), accent: true },
                            { k: "Gateway / Router", v: wifiGateway || "-", accent: false },
                            { k: "IPv6 Link-Local", v: wifiIpv6 || "-", accent: false },
                            { k: tr("Frequenza e canale", "Frequency & Channel", "Fréquence et canal"), v: wifiFreq > 0 ? (bandLabel(wifiFreq) + " · " + wifiFreq + " MHz (ch " + wifiChannel + ")") : "-", accent: false },
                            { k: tr("Segnale", "Signal", "Signal"), v: wifiMode === "ap" ? (tr("AP locale · Client: ", "Local AP · Clients: ", "AP local · Clients : ") + wifiApClients) : (wifiSignal !== 0 ? (wifiSignal + " dBm (" + wifiBars + "/4 " + tr("tacche", "bars", "barres") + ")") : "-"), accent: false },
                            { k: tr("Sicurezza e stato WPA", "Security & WPA State", "Sécurité et état WPA"), v: (wifiSecurity || "-") + " · " + (wifiWpaState || "-"), accent: false },
                            { k: "MAC / BSSID", v: (wifiMac || "-") + (wifiBssid ? (" / " + wifiBssid) : ""), accent: false },
                            { k: tr("Traffico dati (RX / TX)", "Data Traffic (RX / TX)", "Trafic de données (RX / TX)"), v: "RX " + formatBytes(wifiRxBytes) + "  /  TX " + formatBytes(wifiTxBytes), accent: false }
                        ]
                        delegate: Item {
                            width: (contentArea.width - 72 - 44) / 2
                            height: 86

                            Column {
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.left: parent.left; anchors.right: parent.right
                                spacing: 2

                                Text {
                                    text: modelData.k
                                    color: cTextSub
                                    font.family: "HKMC_FONT_R"
                                    font.pixelSize: 22
                                }
                                Text {
                                    text: modelData.v
                                    color: modelData.accent && wifiConnected ? cAccent : cTextStrong
                                    font.family: modelData.accent ? "HKMC_FONT_B" : "HKMC_FONT_R"
                                    font.pixelSize: 27
                                    elide: Text.ElideRight
                                    width: parent.width
                                }
                            }

                            Rectangle {
                                anchors.bottom: parent.bottom; anchors.left: parent.left; anchors.right: parent.right
                                height: 1; color: cDivider
                                visible: index < 8
                            }
                        }
                    }
                }
            }
        }

        // =====================================================================
        // TAB 3: WI-FI NETWORKS
        // =====================================================================
        Item {
            visible: appRoot.currentTab === 3
            anchors.fill: parent

            Column {
                anchors.fill: parent
                anchors.leftMargin: 36; anchors.rightMargin: 36
                anchors.topMargin: 16
                spacing: 12

                Item {
                    width: parent.width; height: 70

                    Text {
                        anchors.left: parent.left
                        anchors.verticalCenter: parent.verticalCenter
                        text: showSavedOnly ? tr("Reti Wi-Fi salvate", "Saved Wi-Fi Networks", "Réseaux Wi-Fi enregistrés") : tr("Reti Wi-Fi disponibili", "Available Wi-Fi Networks", "Réseaux Wi-Fi disponibles")
                        color: cTextStrong
                        font.family: "HKMC_FONT_B"
                        font.pixelSize: 32
                    }

                    Row {
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 12

                        Rectangle {
                            width: 215; height: 58; radius: 12
                            color: svTogMa.pressed ? cBtnPressed : (showSavedOnly ? cRailActiveBg : cBtnBg)
                            border.color: showSavedOnly ? cAccent : cBtnBorder
                            border.width: showSavedOnly ? 2 : 1
                            Text {
                                anchors.centerIn: parent
                                text: showSavedOnly ? tr("Mostra scan", "Show Scan", "Voir le scan") : (tr("Salvate (", "Saved (", "Enregistrés (") + savedModel.count + ")")
                                color: showSavedOnly ? cAccent : cText
                                font.family: "HKMC_FONT_R"; font.pixelSize: 24
                            }
                            MouseArea {
                                id: svTogMa; anchors.fill: parent
                                onClicked: { playBeep(); showSavedOnly = !showSavedOnly; fetchSavedWifi(); }
                            }
                        }

                        Rectangle {
                            width: 225; height: 58; radius: 12
                            color: manMa.pressed ? cBtnPressed : cBtnBg
                            border.color: manMa.pressed ? cAccent : cBtnBorder
                            border.width: 1
                            Text {
                                anchors.centerIn: parent
                                text: tr("+ Rete manuale", "+ Add Manually", "+ Ajout manuel")
                                color: manMa.pressed ? cAccent : cText
                                font.family: "HKMC_FONT_R"; font.pixelSize: 24
                            }
                            MouseArea {
                                id: manMa; anchors.fill: parent
                                onClicked: { playBeep(); openManualSsidKeyboard(); }
                            }
                        }

                        Rectangle {
                            width: 215; height: 58; radius: 12
                            color: scanMa.pressed ? "#0089C2" : cAccent
                            Text {
                                anchors.centerIn: parent
                                text: scanInProgress ? tr("Scansione...", "Scanning...", "Scan en cours...") : tr("Cerca reti", "Scan", "Scanner")
                                color: "#FFFFFF"
                                font.family: "HKMC_FONT_B"; font.pixelSize: 25
                            }
                            MouseArea {
                                id: scanMa; anchors.fill: parent
                                enabled: !scanInProgress
                                onClicked: { playBeep(); showSavedOnly = false; scanWifi(); }
                            }
                        }
                    }

                    Rectangle {
                        anchors.bottom: parent.bottom; anchors.left: parent.left; anchors.right: parent.right
                        height: 1; color: cDividerStrong
                    }
                }

                // Banner when CarPlay AP occupies wlan0
                Rectangle {
                    visible: !showSavedOnly && (scanApBlocked || wifiMode === "ap")
                    width: parent.width; height: 102; radius: 14
                    color: cCardBg
                    border.color: cWarn
                    border.width: 2

                    Column {
                        anchors.left: parent.left; anchors.leftMargin: 24
                        anchors.right: stopApBtn.left; anchors.rightMargin: 20
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 4
                        Text {
                            text: tr("CarPlay AP attivo su wlan0 (", "CarPlay AP active on wlan0 (", "AP CarPlay actif sur wlan0 (") + cpApSsid + ")"
                            color: cTextStrong
                            font.family: "HKMC_FONT_B"; font.pixelSize: 26
                        }
                        Text {
                            text: tr("Metti in pausa CarPlay AP per cercare e collegarti a un Wi-Fi (nessun riavvio).", "Pause CarPlay AP to scan and join a Wi-Fi network (no reboot).", "Mettez l'AP CarPlay en pause pour scanner et rejoindre un réseau Wi-Fi (sans redémarrage).")
                            color: cTextSub
                            font.family: "HKMC_FONT_R"; font.pixelSize: 22
                            elide: Text.ElideRight; width: parent.width
                        }
                    }

                    Rectangle {
                        id: stopApBtn
                        anchors.right: parent.right; anchors.rightMargin: 20
                        anchors.verticalCenter: parent.verticalCenter
                        width: 340; height: 64; radius: 12
                        color: stopApScanMa.pressed ? "#0089C2" : cAccent
                        Text {
                            anchors.centerIn: parent
                            text: tr("Spegni AP e cerca reti", "Pause AP & Scan Wi-Fi", "Pause AP et scan Wi-Fi")
                            color: "#FFFFFF"
                            font.family: "HKMC_FONT_B"; font.pixelSize: 24
                        }
                        MouseArea {
                            id: stopApScanMa; anchors.fill: parent
                            onClicked: {
                                playBeep();
                                runAction(
                                    tr("Arresto CarPlay AP (live)...", "Pausing CarPlay AP (live)...", "Mise en pause de l'AP CarPlay (à chaud)..."),
                                    "/api/carplay/live-off", "",
                                    function(err, d) {
                                        if (!err && d && d.ok) {
                                            scanApBlocked = false;
                                            scanWifi();
                                        }
                                    },
                                    tr("CarPlay AP in pausa. Scansione reti in corso...", "CarPlay AP paused. Scanning networks...", "AP CarPlay en pause. Scan des réseaux...")
                                );
                            }
                        }
                    }
                }

                // Scanned Networks List
                ListView {
                    id: wifiListView
                    visible: !showSavedOnly
                    width: parent.width
                    height: parent.height - 90 - ((scanApBlocked || wifiMode === "ap") ? 114 : 0)
                    clip: true
                    model: scanModel

                    delegate: Rectangle {
                        id: netRow
                        width: wifiListView.width
                        height: 94
                        property bool isCurrent: (wifiMode === "client" && wifiSsid === model.ssid)
                        property bool isSaved: appRoot.isNetworkSaved(model.ssid)
                        property int rowBars: model.signal_bars
                        color: isCurrent ? cRailActiveBg : "transparent"

                        Row {
                            id: sigBarsRow
                            anchors.left: parent.left; anchors.leftMargin: 12
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 5
                            Repeater {
                                model: 4
                                delegate: Rectangle {
                                    width: 9
                                    height: 14 + index * 9
                                    radius: 3
                                    anchors.bottom: parent.bottom
                                    color: netRow.rowBars > index ? cAccent : cSwitchOff
                                }
                            }
                        }

                        Column {
                            anchors.left: sigBarsRow.right; anchors.leftMargin: 24
                            anchors.right: rowBtns.left; anchors.rightMargin: 18
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 4
                            Row {
                                width: parent.width
                                clip: true
                                spacing: 12
                                Text {
                                    width: Math.min(implicitWidth, parent.width - (netRow.isCurrent ? 150 : (netRow.isSaved ? 126 : 0)))
                                    elide: Text.ElideRight
                                    textFormat: Text.PlainText
                                    text: model.ssid
                                    color: netRow.isCurrent ? cAccent : cTextStrong
                                    font.family: netRow.isCurrent ? "HKMC_FONT_B" : "HKMC_FONT_R"
                                    font.pixelSize: 31
                                }
                                Rectangle {
                                    visible: netRow.isCurrent
                                    width: 132; height: 30; radius: 15
                                    anchors.verticalCenter: parent.verticalCenter
                                    color: "transparent"; border.color: cTeal; border.width: 2
                                    Text { anchors.centerIn: parent; text: tr("Connessa", "Connected", "Connecté"); color: cTeal; font.family: "HKMC_FONT_B"; font.pixelSize: 18 }
                                }
                                Rectangle {
                                    visible: !netRow.isCurrent && netRow.isSaved
                                    width: 108; height: 30; radius: 15
                                    anchors.verticalCenter: parent.verticalCenter
                                    color: "transparent"; border.color: cAccent; border.width: 1
                                    Text { anchors.centerIn: parent; text: tr("Salvata", "Saved", "Enregistré"); color: cAccent; font.family: "HKMC_FONT_R"; font.pixelSize: 18 }
                                }
                            }
                            Text {
                                text: (model.bands ? model.bands : bandLabel(model.freq_mhz)) + " (ch " + model.channel + ")  ·  " + model.security + "  ·  " + model.signal_dbm + " dBm"
                                color: model.security === "WPA3-SAE" ? cWarn : cTextSub
                                font.family: "HKMC_FONT_R"
                                font.pixelSize: 22
                            }
                        }

                        Row {
                            id: rowBtns
                            anchors.right: parent.right; anchors.rightMargin: 8
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 12

                            Rectangle {
                                visible: netRow.isSaved && !netRow.isCurrent
                                width: 146; height: 58; radius: 12
                                color: pwdMa.pressed ? cBtnPressed : cBtnBg
                                border.color: pwdMa.pressed ? cAccent : cBtnBorder
                                border.width: 1
                                Text { anchors.centerIn: parent; text: "Password"; color: cText; font.family: "HKMC_FONT_R"; font.pixelSize: 22 }
                                MouseArea {
                                    id: pwdMa; anchors.fill: parent
                                    onClicked: { playBeep(); openPasswordKeyboard(model.ssid); }
                                }
                            }

                            Rectangle {
                                width: 196; height: 58; radius: 12
                                color: netRow.isCurrent
                                       ? (connMa.pressed ? cBtnPressed : cBtnBg)
                                       : (connMa.pressed ? cBtnPressed : cBtnBg)
                                border.color: netRow.isCurrent ? cDanger : (model.security === "WPA3-SAE" ? cWarn : cAccent)
                                border.width: 1
                                Text {
                                    anchors.centerIn: parent
                                    text: netRow.isCurrent ? tr("Disconnetti", "Disconnect", "Déconnecter") : (model.security === "OPEN" || netRow.isSaved ? tr("Connetti", "Connect", "Connecter") : tr("Connetti...", "Connect...", "Connecter..."))
                                    color: netRow.isCurrent ? cDanger : (model.security === "WPA3-SAE" ? cWarn : cAccent)
                                    font.family: "HKMC_FONT_B"; font.pixelSize: 24
                                }
                                MouseArea {
                                    id: connMa; anchors.fill: parent
                                    onClicked: {
                                        playBeep();
                                        if (netRow.isCurrent) {
                                            runAction(
                                                tr("Disconnessione Wi-Fi...", "Disconnecting Wi-Fi...", "Déconnexion du Wi-Fi..."),
                                                "/api/wifi/disconnect", "", null,
                                                tr("Wi-Fi disconnesso.", "Wi-Fi disconnected.", "Wi-Fi déconnecté.")
                                            );
                                        } else if (model.security === "WPA3-SAE") {
                                            showToast(tr("WPA3-only non supportato da Gen5W. Su iPhone attiva 'Massima compatibilita' in Hotspot.", "WPA3-only is unsupported on Gen5W. On iPhone enable 'Maximize Compatibility' in Personal Hotspot.", "Le WPA3 seul n'est pas pris en charge sur Gen5W. Sur iPhone, activez « Maximiser la compatibilité » dans Partage de connexion."), true);
                                        } else if (netRow.isSaved) {
                                            connectToNetwork(model.ssid, "", true);
                                        } else if (model.security === "OPEN") {
                                            connectToNetwork(model.ssid, "", false);
                                        } else {
                                            openPasswordKeyboard(model.ssid);
                                        }
                                    }
                                }
                            }
                        }

                        Rectangle {
                            anchors.bottom: parent.bottom; anchors.left: parent.left; anchors.right: parent.right
                            height: 1; color: cDivider
                        }
                    }

                    Text {
                        anchors.centerIn: parent
                        visible: scanModel.count === 0 && !scanInProgress && !(scanApBlocked || wifiMode === "ap")
                        text: tr("Nessuna rete trovata. Tocca 'Cerca reti' per eseguire la scansione.", "No networks found. Tap 'Scan' to search nearby Wi-Fi.", "Aucun réseau trouvé. Touchez « Scanner » pour chercher les Wi-Fi à proximité.")
                        color: cTextSub
                        font.family: "HKMC_FONT_R"
                        font.pixelSize: 26
                    }
                }

                // Saved Networks List
                ListView {
                    id: savedListView
                    visible: showSavedOnly
                    width: parent.width
                    height: parent.height - 90
                    clip: true
                    model: savedModel

                    delegate: Rectangle {
                        id: savedRow
                        width: savedListView.width
                        height: 92
                        property bool isCurrent: (wifiMode === "client" && wifiSsid === model.ssid)
                        color: isCurrent ? cRailActiveBg : "transparent"

                        Column {
                            anchors.left: parent.left; anchors.leftMargin: 12
                            anchors.right: svBtns.left; anchors.rightMargin: 18
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 4
                            Text {
                                width: parent.width
                                elide: Text.ElideRight
                                textFormat: Text.PlainText
                                text: model.ssid
                                color: savedRow.isCurrent ? cAccent : cTextStrong
                                font.family: "HKMC_FONT_R"; font.pixelSize: 31
                            }
                            Text {
                                text: tr("Sicurezza: ", "Security: ", "Sécurité : ") + model.security + (model.has_psk ? tr(" · Password salvata", " · Saved password", " · Mot de passe enregistré") : tr(" · Rete aperta", " · Open network", " · Réseau ouvert"))
                                color: cTextSub; font.family: "HKMC_FONT_R"; font.pixelSize: 22
                            }
                        }

                        Row {
                            id: svBtns
                            anchors.right: parent.right; anchors.rightMargin: 8
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 12

                            Rectangle {
                                width: 165; height: 58; radius: 12
                                color: fgtMa.pressed ? cBtnPressed : cBtnBg
                                border.color: cBtnBorder; border.width: 1
                                Text { anchors.centerIn: parent; text: tr("Dimentica", "Forget", "Oublier"); color: cDanger; font.family: "HKMC_FONT_R"; font.pixelSize: 23 }
                                MouseArea {
                                    id: fgtMa; anchors.fill: parent
                                    onClicked: {
                                        playBeep();
                                        runAction(
                                            tr("Rimozione rete...", "Forgetting network...", "Suppression du réseau..."),
                                            "/api/wifi/forget",
                                            "ssid=" + encodeURIComponent(model.ssid),
                                            function() { fetchSavedWifi(); },
                                            tr("Rete rimossa.", "Network forgotten.", "Réseau oublié.")
                                        );
                                    }
                                }
                            }

                            Rectangle {
                                width: 185; height: 58; radius: 12
                                color: savedRow.isCurrent ? "transparent" : (scMa.pressed ? cBtnPressed : cBtnBg)
                                border.color: savedRow.isCurrent ? cTeal : cAccent; border.width: 1
                                Text {
                                    anchors.centerIn: parent
                                    text: savedRow.isCurrent ? tr("Connessa", "Connected", "Connecté") : tr("Connetti", "Connect", "Connecter")
                                    color: savedRow.isCurrent ? cTeal : cAccent
                                    font.family: "HKMC_FONT_B"; font.pixelSize: 24
                                }
                                MouseArea {
                                    id: scMa; anchors.fill: parent
                                    enabled: !savedRow.isCurrent
                                    onClicked: { playBeep(); connectToNetwork(model.ssid, "", true); }
                                }
                            }
                        }

                        Rectangle {
                            anchors.bottom: parent.bottom; anchors.left: parent.left; anchors.right: parent.right
                            height: 1; color: cDivider
                        }
                    }

                    Text {
                        anchors.centerIn: parent
                        visible: savedModel.count === 0
                        text: tr("Nessuna rete salvata. Collegati a una rete Wi-Fi per salvarla.", "No saved networks yet. Connect to a Wi-Fi network to save it.", "Aucun réseau enregistré. Connectez-vous à un réseau Wi-Fi pour l'enregistrer.")
                        color: cTextSub; font.family: "HKMC_FONT_R"; font.pixelSize: 26
                    }
                }
            }
        }

        // =====================================================================
        // TAB 4: TOOLS & LOGS (Log Viewer + USB Export, CAN Logger, Run from USB)
        // =====================================================================
        Item {
            visible: appRoot.currentTab === 4
            anchors.fill: parent

            // Top OOTB Segmented Sub-Tab Bar (y: 0..68)
            Item {
                id: toolsTopBar
                x: 0; y: 0; width: parent.width; height: 68

                Row {
                    anchors.left: parent.left; anchors.leftMargin: 32
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 12

                    Repeater {
                        model: [
                            { title: tr("Log & Esporta", "Logs & Export", "Logs et export") },
                            { title: tr("Logger CAN", "CAN Logger", "Logger CAN") },
                            { title: tr("Esegui da USB", "Run from USB", "Script USB") },
                            { title: tr("Logo Avvio", "Boot Logo", "Logo démarrage") }
                        ]
                        delegate: Rectangle {
                            width: 244; height: 50; radius: 12
                            property bool active: appRoot.toolsSubTab === index
                            color: active ? cAccent : (tsMa.pressed ? cBtnPressed : cBtnBg)
                            border.color: active ? cAccent : cBtnBorder
                            border.width: 1
                            Text {
                                anchors.centerIn: parent
                                text: modelData.title
                                color: parent.active ? "#FFFFFF" : cText
                                font.family: parent.active ? "HKMC_FONT_B" : "HKMC_FONT_R"
                                font.pixelSize: 23
                            }
                            MouseArea {
                                id: tsMa; anchors.fill: parent
                                onClicked: {
                                    playBeep();
                                    appRoot.toolsSubTab = index;
                                    if (index === 0) fetchLogsList(true);
                                    else if (index === 1) { fetchStatus(); refreshCanPreview(); }
                                    else if (index === 2) { fetchUsbFiles(); refreshUsbRunOutput(); }
                                    else fetchStatus();
                                }
                            }
                        }
                    }
                }

                // Right live CAN indicator pill when recording
                Rectangle {
                    visible: canLogRunning
                    anchors.right: parent.right; anchors.rightMargin: 32
                    anchors.verticalCenter: parent.verticalCenter
                    width: 220; height: 42; radius: 21
                    color: cCardBg
                    border.color: cDanger; border.width: 1

                    Row {
                        anchors.centerIn: parent
                        spacing: 10
                        Rectangle { width: 12; height: 12; radius: 6; anchors.verticalCenter: parent.verticalCenter; color: cDanger }
                        Text {
                            text: "CAN REC · " + canLogLines
                            color: cDanger
                            font.family: "HKMC_FONT_B"; font.pixelSize: 21
                        }
                    }
                }

                Rectangle {
                    anchors.bottom: parent.bottom; anchors.left: parent.left; anchors.right: parent.right
                    height: 1; color: cDividerStrong
                }
            }

            // -----------------------------------------------------------------
            // SUBTAB 0: LOG VIEWER & USB EXPORT
            // -----------------------------------------------------------------
            Item {
                visible: toolsSubTab === 0
                x: 0; y: 68; width: parent.width; height: parent.height - 68

                // Left File List (x: 0..490)
                Item {
                    x: 0; y: 0; width: 490; height: parent.height

                    ListView {
                        id: logsListView
                        anchors.fill: parent
                        clip: true
                        model: logsModel

                        delegate: Rectangle {
                            width: logsListView.width; height: 74
                            property bool sel: appRoot.selectedLogKey === model.key
                            color: logItemMa.pressed ? cRowPressed : (sel ? cRailActiveBg : "transparent")

                            Column {
                                anchors.left: parent.left; anchors.leftMargin: 24
                                anchors.right: logSizeTxt.left; anchors.rightMargin: 10
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 2

                                Text {
                                    width: parent.width
                                    elide: Text.ElideRight
                                    textFormat: Text.PlainText
                                    text: model.name
                                    color: parent.parent.sel ? cAccent : cTextStrong
                                    font.family: parent.parent.sel ? "HKMC_FONT_B" : "HKMC_FONT_R"
                                    font.pixelSize: 23
                                }
                                Text {
                                    text: model.group.toUpperCase()
                                    color: cTextSub
                                    font.family: "HKMC_FONT_R"
                                    font.pixelSize: 17
                                }
                            }

                            Text {
                                id: logSizeTxt
                                anchors.right: parent.right; anchors.rightMargin: 18
                                anchors.verticalCenter: parent.verticalCenter
                                text: formatBytes(model.size)
                                color: cTextSub
                                font.family: "HKMC_FONT_R"
                                font.pixelSize: 19
                            }

                            Rectangle {
                                anchors.bottom: parent.bottom; anchors.left: parent.left; anchors.right: parent.right
                                height: 1; color: cDivider
                            }

                            MouseArea {
                                id: logItemMa; anchors.fill: parent
                                onClicked: {
                                    playBeep();
                                    readLogFile(model.key, model.name);
                                }
                            }
                        }

                        Text {
                            anchors.centerIn: parent
                            visible: logsModel.count === 0
                            text: tr("Nessun log trovato.", "No logs found.", "Aucun log trouvé.")
                            color: cTextSub; font.family: "HKMC_FONT_R"; font.pixelSize: 24
                        }
                    }
                }

                Rectangle { x: 490; y: 0; width: 1; height: parent.height; color: cDividerStrong }

                // Right Log Reader & Actions (x: 491..1540)
                Item {
                    x: 491; y: 0; width: parent.width - 491; height: parent.height

                    // Action Bar
                    Item {
                        id: logActBar
                        x: 0; y: 0; width: parent.width; height: 70

                        Text {
                            anchors.left: parent.left; anchors.leftMargin: 24
                            anchors.right: logBtnsRow.left; anchors.rightMargin: 12
                            anchors.verticalCenter: parent.verticalCenter
                            elide: Text.ElideRight
                            textFormat: Text.PlainText
                            text: selectedLogName.length ? (selectedLogName + (selectedLogTruncated ? tr(" (ultimi 24 KB)", " (last 24 KB)", " (derniers 24 Ko)") : "")) : tr("Seleziona un file di log", "Select a log file", "Sélectionnez un fichier log")
                            color: cTextStrong
                            font.family: "HKMC_FONT_B"; font.pixelSize: 24
                        }

                        Row {
                            id: logBtnsRow
                            anchors.right: parent.right; anchors.rightMargin: 24
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 10

                            Rectangle {
                                width: 132; height: 48; radius: 10
                                color: logRefMa.pressed ? cBtnPressed : cBtnBg
                                border.color: cBtnBorder; border.width: 1
                                Text { anchors.centerIn: parent; text: tr("Aggiorna", "Refresh", "Actualiser"); color: cText; font.family: "HKMC_FONT_R"; font.pixelSize: 21 }
                                MouseArea {
                                    id: logRefMa; anchors.fill: parent
                                    onClicked: { playBeep(); fetchLogsList(true); }
                                }
                            }

                            Rectangle {
                                visible: selectedLogKey.length > 0
                                width: 130; height: 48; radius: 10
                                color: logDelMa.pressed ? cBtnPressed : cBtnBg
                                border.color: cBtnBorder; border.width: 1
                                Text { anchors.centerIn: parent; text: tr("Elimina", "Delete", "Supprimer"); color: cDanger; font.family: "HKMC_FONT_R"; font.pixelSize: 21 }
                                MouseArea {
                                    id: logDelMa; anchors.fill: parent
                                    onClicked: {
                                        playBeep();
                                        runAction(
                                            tr("Eliminazione file...", "Deleting file...", "Suppression du fichier..."),
                                            "/api/logs/delete", "extra=" + encodeURIComponent(selectedLogKey),
                                            function() { fetchLogsList(true); }
                                        );
                                    }
                                }
                            }

                            Rectangle {
                                width: 218; height: 48; radius: 10
                                color: logExpMa.pressed ? "#0089C2" : cAccent
                                Text { anchors.centerIn: parent; text: tr("Esporta tutto su USB", "Export All to USB", "Tout exporter (USB)"); color: "#FFFFFF"; font.family: "HKMC_FONT_B"; font.pixelSize: 21 }
                                MouseArea {
                                    id: logExpMa; anchors.fill: parent
                                    onClicked: {
                                        playBeep();
                                        runAction(
                                            tr("Esportazione log su USB...", "Exporting logs to USB...", "Export des logs vers l'USB..."),
                                            "/api/logs/export", ""
                                        );
                                    }
                                }
                            }
                        }
                    }

                    // Monospace Log Viewer Box
                    Rectangle {
                        x: 24; y: 74; width: parent.width - 48; height: parent.height - 94; radius: 12
                        color: cCardBg
                        border.color: cDividerStrong
                        border.width: 1
                        clip: true

                        Flickable {
                            anchors.fill: parent
                            anchors.margins: 16
                            contentWidth: width
                            contentHeight: logTextBody.height
                            clip: true
                            boundsBehavior: Flickable.StopAtBounds

                            Text {
                                id: logTextBody
                                width: parent.width
                                textFormat: Text.PlainText
                                wrapMode: Text.WrapAnywhere
                                text: logLoading ? tr("Caricamento...", "Loading...", "Chargement...") : selectedLogContent
                                color: cText
                                font.family: monoFont.name.length ? monoFont.name : "monospace"
                                font.pixelSize: 18
                            }
                        }
                    }
                }
            }

            // -----------------------------------------------------------------
            // SUBTAB 1: CAN BUS LOGGER + EVENT MARKERS
            // -----------------------------------------------------------------
            Item {
                visible: toolsSubTab === 1
                x: 0; y: 68; width: parent.width; height: parent.height - 68

                // Left Controls (x: 0..640)
                Column {
                    x: 0; y: 0; width: 640; height: parent.height

                    // Toggle Row
                    Rectangle {
                        width: parent.width; height: 100
                        color: canTogMa.pressed ? cRowPressed : "transparent"

                        Column {
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.left: parent.left; anchors.leftMargin: 32
                            anchors.right: canSwitch.left; anchors.rightMargin: 20
                            spacing: 4

                            Text {
                                text: tr("Registrazione bus CAN", "CAN Bus Logging", "Enregistrement du bus CAN")
                                color: cTextStrong
                                font.family: "HKMC_FONT_R"; font.pixelSize: 30
                            }
                            Text {
                                text: canLogRunning
                                      ? (canLogFile + " · " + canLogLines + tr(" righe (", " lines (", " lignes (") + formatBytes(canLogSize) + ")")
                                      : tr("Spento — cattura TX/RX/SIG dal trace DLT (max 40 MB)", "Off — captures TX/RX/SIG from DLT trace (40 MB cap)", "Désactivé — capture TX/RX/SIG depuis la trace DLT (max 40 Mo)")
                                color: canLogRunning ? cDanger : cTextSub
                                font.family: canLogRunning ? "HKMC_FONT_B" : "HKMC_FONT_R"
                                font.pixelSize: 20
                                elide: Text.ElideRight; width: parent.width
                            }
                        }

                        Rectangle {
                            id: canSwitch
                            anchors.right: parent.right; anchors.rightMargin: 32
                            anchors.verticalCenter: parent.verticalCenter
                            width: 104; height: 50; radius: 25
                            color: canLogRunning ? cDanger : cSwitchOff

                            Rectangle {
                                width: 40; height: 40; radius: 20
                                y: 5
                                x: canLogRunning ? 59 : 5
                                color: "#FFFFFF"
                                Behavior on x { NumberAnimation { duration: 150 } }
                            }
                        }

                        Rectangle {
                            anchors.bottom: parent.bottom; anchors.left: parent.left; anchors.right: parent.right
                            anchors.leftMargin: 32; anchors.rightMargin: 32
                            height: 1; color: cDivider
                        }

                        MouseArea {
                            id: canTogMa; anchors.fill: parent
                            onClicked: {
                                playBeep();
                                if (canLogRunning) {
                                    runAction(
                                        tr("Arresto logger CAN...", "Stopping CAN logger...", "Arrêt du logger CAN..."),
                                        "/api/canlog/stop", "",
                                        function() { refreshCanPreview(); }
                                    );
                                } else {
                                    runAction(
                                        tr("Avvio logger CAN...", "Starting CAN logger...", "Démarrage du logger CAN..."),
                                        "/api/canlog/start", "",
                                        function() { refreshCanPreview(); }
                                    );
                                }
                            }
                        }
                    }

                    // Event Markers Section
                    Item {
                        width: parent.width; height: 278

                        Column {
                            anchors.fill: parent
                            anchors.leftMargin: 32; anchors.rightMargin: 32
                            anchors.topMargin: 16
                            spacing: 11

                            Text {
                                text: tr("Inserisci marker evento (MARK)", "Drop Event Marker (MARK)", "Insérer un marqueur (MARK)")
                                color: cTextStrong
                                font.family: "HKMC_FONT_B"; font.pixelSize: 24
                            }

                            Grid {
                                columns: 2
                                spacing: 11
                                width: parent.width

                                Repeater {
                                    model: ["Test", "Climate", "Lights", "Gear"]
                                    delegate: Rectangle {
                                        width: (parent.width - 11) / 2; height: 54; radius: 12
                                        color: mkMa.pressed ? cBtnPressed : cBtnBg
                                        border.color: canLogRunning ? cAccent : cBtnBorder
                                        border.width: 1
                                        opacity: canLogRunning ? 1.0 : 0.55

                                        Text {
                                            anchors.centerIn: parent
                                            text: "MARK: " + modelData
                                            color: canLogRunning ? cAccent : cTextSub
                                            font.family: "HKMC_FONT_B"; font.pixelSize: 22
                                        }
                                        MouseArea {
                                            id: mkMa; anchors.fill: parent
                                            enabled: canLogRunning
                                            onClicked: {
                                                playBeep();
                                                runAction(
                                                    tr("Salvataggio marker...", "Stamping marker...", "Insertion du marqueur..."),
                                                    "/api/canlog/mark", "extra=" + encodeURIComponent(modelData),
                                                    function() { refreshCanPreview(); }
                                                );
                                            }
                                        }
                                    }
                                }
                            }

                            Rectangle {
                                width: parent.width; height: 54; radius: 12
                                color: mkCustMa.pressed ? cBtnPressed : cBtnBg
                                border.color: canLogRunning ? cAccent : cBtnBorder
                                border.width: 1
                                opacity: canLogRunning ? 1.0 : 0.55
                                Text {
                                    anchors.centerIn: parent
                                    text: tr("+ Marker personalizzato (tastiera)", "+ Custom Marker (Keyboard)", "+ Marqueur personnalisé (clavier)")
                                    color: canLogRunning ? cTextStrong : cTextSub
                                    font.family: "HKMC_FONT_R"; font.pixelSize: 22
                                }
                                MouseArea {
                                    id: mkCustMa; anchors.fill: parent
                                    enabled: canLogRunning
                                    onClicked: { playBeep(); openCanMarkerKeyboard(); }
                                }
                            }
                        }
                    }

                    // Bottom Export Button
                    Item {
                        width: parent.width; height: 84
                        Rectangle {
                            anchors.left: parent.left; anchors.leftMargin: 32
                            anchors.right: parent.right; anchors.rightMargin: 32
                            anchors.verticalCenter: parent.verticalCenter
                            height: 58; radius: 14
                            color: canExpMa.pressed ? "#0089C2" : cAccent
                            Text {
                                anchors.centerIn: parent
                                text: tr("Esporta catture CAN e log su USB", "Export CAN Captures & Logs to USB", "Exporter captures CAN et logs (USB)")
                                color: "#FFFFFF"
                                font.family: "HKMC_FONT_B"; font.pixelSize: 24
                            }
                            MouseArea {
                                id: canExpMa; anchors.fill: parent
                                onClicked: {
                                    playBeep();
                                    runAction(tr("Esportazione su USB...", "Exporting to USB...", "Export vers l'USB..."), "/api/logs/export", "");
                                }
                            }
                        }
                    }
                }

                Rectangle { x: 640; y: 0; width: 1; height: parent.height; color: cDividerStrong }

                // Right Live CAN Preview
                Item {
                    x: 641; y: 0; width: parent.width - 641; height: parent.height

                    Item {
                        x: 0; y: 0; width: parent.width; height: 66
                        Text {
                            anchors.left: parent.left; anchors.leftMargin: 24
                            anchors.verticalCenter: parent.verticalCenter
                            text: tr("Anteprima live (can-log.log)", "Live Preview (can-log.log)", "Aperçu en direct (can-log.log)")
                            color: cTextStrong
                            font.family: "HKMC_FONT_B"; font.pixelSize: 24
                        }
                        Rectangle {
                            anchors.right: parent.right; anchors.rightMargin: 24
                            anchors.verticalCenter: parent.verticalCenter
                            width: 150; height: 46; radius: 10
                            color: canRefMa.pressed ? cBtnPressed : cBtnBg
                            border.color: cBtnBorder; border.width: 1
                            Text { anchors.centerIn: parent; text: tr("Aggiorna", "Refresh", "Actualiser"); color: cText; font.family: "HKMC_FONT_R"; font.pixelSize: 21 }
                            MouseArea {
                                id: canRefMa; anchors.fill: parent
                                onClicked: { playBeep(); fetchStatus(); refreshCanPreview(); }
                            }
                        }
                    }

                    Rectangle {
                        x: 24; y: 70; width: parent.width - 48; height: parent.height - 90; radius: 12
                        color: cCardBg
                        border.color: cDividerStrong
                        border.width: 1
                        clip: true

                        Flickable {
                            anchors.fill: parent
                            anchors.margins: 16
                            contentWidth: width
                            contentHeight: canPrevTxt.height
                            clip: true
                            boundsBehavior: Flickable.StopAtBounds

                            Text {
                                id: canPrevTxt
                                width: parent.width
                                textFormat: Text.PlainText
                                wrapMode: Text.WrapAnywhere
                                text: canPreviewText
                                color: cText
                                font.family: monoFont.name.length ? monoFont.name : "monospace"
                                font.pixelSize: 18
                            }
                        }
                    }
                }
            }

            // -----------------------------------------------------------------
            // SUBTAB 2: RUN SCRIPT FROM USB
            // -----------------------------------------------------------------
            Item {
                visible: toolsSubTab === 2
                x: 0; y: 68; width: parent.width; height: parent.height - 68

                // Left USB Script List (x: 0..560)
                Item {
                    x: 0; y: 0; width: 560; height: parent.height

                    Item {
                        id: usbHdr
                        x: 0; y: 0; width: parent.width; height: 68
                        Text {
                            anchors.left: parent.left; anchors.leftMargin: 28
                            anchors.verticalCenter: parent.verticalCenter
                            text: tr("Script su chiavetta USB", "Scripts on USB Stick", "Scripts sur clé USB")
                            color: cTextStrong
                            font.family: "HKMC_FONT_B"; font.pixelSize: 24
                        }
                        Rectangle {
                            anchors.right: parent.right; anchors.rightMargin: 20
                            anchors.verticalCenter: parent.verticalCenter
                            width: 150; height: 46; radius: 10
                            color: usbScanMa.pressed ? cBtnPressed : cBtnBg
                            border.color: cBtnBorder; border.width: 1
                            Text { anchors.centerIn: parent; text: tr("Cerca USB", "Rescan USB", "Scanner USB"); color: cText; font.family: "HKMC_FONT_R"; font.pixelSize: 20 }
                            MouseArea {
                                id: usbScanMa; anchors.fill: parent
                                onClicked: { playBeep(); fetchUsbFiles(); showToast(tr("Chiavette USB aggiornate.", "USB drives rescanned.", "Clés USB analysées."), false); }
                            }
                        }
                        Rectangle { anchors.bottom: parent.bottom; anchors.left: parent.left; anchors.right: parent.right; height: 1; color: cDivider }
                    }

                    ListView {
                        id: usbListView
                        x: 0; y: 68; width: parent.width; height: parent.height - 68
                        clip: true
                        model: usbFilesModel

                        delegate: Rectangle {
                            width: usbListView.width; height: 82
                            property bool sel: appRoot.selectedUsbPath === model.path
                            color: usbRowMa.pressed ? cRowPressed : (sel ? cRailActiveBg : "transparent")

                            Column {
                                anchors.left: parent.left; anchors.leftMargin: 28
                                anchors.right: usbSzTxt.left; anchors.rightMargin: 12
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: 3

                                Text {
                                    width: parent.width
                                    elide: Text.ElideRight
                                    textFormat: Text.PlainText
                                    text: model.name
                                    color: parent.parent.sel ? cAccent : cTextStrong
                                    font.family: parent.parent.sel ? "HKMC_FONT_B" : "HKMC_FONT_R"
                                    font.pixelSize: 25
                                }
                                Text {
                                    width: parent.width
                                    elide: Text.ElideMiddle
                                    textFormat: Text.PlainText
                                    text: model.mount
                                    color: cTextSub
                                    font.family: "HKMC_FONT_R"; font.pixelSize: 18
                                }
                            }

                            Text {
                                id: usbSzTxt
                                anchors.right: parent.right; anchors.rightMargin: 20
                                anchors.verticalCenter: parent.verticalCenter
                                text: formatBytes(model.size)
                                color: cTextSub
                                font.family: "HKMC_FONT_R"; font.pixelSize: 19
                            }

                            Rectangle { anchors.bottom: parent.bottom; anchors.left: parent.left; anchors.right: parent.right; height: 1; color: cDivider }

                            MouseArea {
                                id: usbRowMa; anchors.fill: parent
                                onClicked: {
                                    playBeep();
                                    selectedUsbPath = model.path;
                                    selectedUsbName = model.name;
                                    selectedUsbMount = model.mount;
                                    selectedUsbSize = model.size;
                                }
                            }
                        }

                        Text {
                            anchors.centerIn: parent
                            width: parent.width - 48
                            horizontalAlignment: Text.AlignHCenter
                            wrapMode: Text.WordWrap
                            visible: usbFilesModel.count === 0
                            text: tr("Nessuno script .sh trovato su /media/usb.\nInserisci una chiavetta USB e premi 'Cerca USB'.", "No .sh scripts found on /media/usb.\nInsert a USB stick and tap 'Rescan USB'.", "Aucun script .sh trouvé sur /media/usb.\nInsérez une clé USB et touchez « Scanner USB ».")
                            color: cTextSub; font.family: "HKMC_FONT_R"; font.pixelSize: 23
                        }
                    }
                }

                Rectangle { x: 560; y: 0; width: 1; height: parent.height; color: cDividerStrong }

                // Right Execution & Output Pane (x: 561..1540)
                Item {
                    x: 561; y: 0; width: parent.width - 561; height: parent.height

                    // Selected File Action Card
                    Rectangle {
                        id: usbRunCard
                        x: 24; y: 18; width: parent.width - 48; height: 108; radius: 14
                        color: cCardBg
                        border.color: cDividerStrong
                        border.width: 1

                        Column {
                            anchors.left: parent.left; anchors.leftMargin: 20
                            anchors.right: usbExecBtn.left; anchors.rightMargin: 16
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 4

                            Text {
                                width: parent.width
                                elide: Text.ElideRight
                                textFormat: Text.PlainText
                                text: selectedUsbName.length ? selectedUsbName : tr("Nessuno script selezionato", "No script selected", "Aucun script sélectionné")
                                color: cTextStrong
                                font.family: "HKMC_FONT_B"; font.pixelSize: 25
                            }
                            Text {
                                width: parent.width
                                elide: Text.ElideMiddle
                                textFormat: Text.PlainText
                                text: selectedUsbPath.length ? (selectedUsbPath + "  (" + formatBytes(selectedUsbSize) + ")") : tr("Copiato in /rw_data/ioniqapp/run (aggira noexec FAT) ed eseguito come root", "Copied to /rw_data/ioniqapp/run (bypasses FAT noexec) and executed as root", "Copié dans /rw_data/ioniqapp/run (contourne le noexec FAT) et exécuté en root")
                                color: cTextSub
                                font.family: "HKMC_FONT_R"; font.pixelSize: 19
                            }
                        }

                        Rectangle {
                            id: usbExecBtn
                            anchors.right: parent.right; anchors.rightMargin: 18
                            anchors.verticalCenter: parent.verticalCenter
                            width: 240; height: 64; radius: 12
                            color: selectedUsbPath.length ? (usbExecMa.pressed ? "#0089C2" : cAccent) : cSwitchOff
                            Text {
                                anchors.centerIn: parent
                                text: tr("Esegui come root", "Run as root", "Exécuter en root")
                                color: "#FFFFFF"
                                font.family: "HKMC_FONT_B"; font.pixelSize: 24
                            }
                            MouseArea {
                                id: usbExecMa; anchors.fill: parent
                                enabled: selectedUsbPath.length > 0
                                onClicked: {
                                    playBeep();
                                    runAction(
                                        tr("Avvio script USB...", "Starting USB script...", "Lancement du script USB..."),
                                        "/api/usb/run", "extra=" + encodeURIComponent(selectedUsbPath),
                                        function() { usbOutRefreshTimer.restart(); }
                                    );
                                }
                            }
                        }
                    }

                    Timer {
                        id: usbOutRefreshTimer
                        interval: 1500
                        repeat: false
                        onTriggered: refreshUsbRunOutput()
                    }

                    Item {
                        x: 24; y: 134; width: parent.width - 48; height: 46
                        Text {
                            anchors.left: parent.left
                            anchors.verticalCenter: parent.verticalCenter
                            text: tr("Output ultima esecuzione (usb-run.log)", "Last Execution Output (usb-run.log)", "Sortie de la dernière exécution (usb-run.log)")
                            color: cTextStrong
                            font.family: "HKMC_FONT_B"; font.pixelSize: 22
                        }
                        Rectangle {
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            width: 150; height: 40; radius: 10
                            color: usbOutRefMa.pressed ? cBtnPressed : cBtnBg
                            border.color: cBtnBorder; border.width: 1
                            Text { anchors.centerIn: parent; text: tr("Aggiorna", "Refresh", "Actualiser"); color: cText; font.family: "HKMC_FONT_R"; font.pixelSize: 20 }
                            MouseArea {
                                id: usbOutRefMa; anchors.fill: parent
                                onClicked: { playBeep(); refreshUsbRunOutput(); }
                            }
                        }
                    }

                    Rectangle {
                        x: 24; y: 188; width: parent.width - 48; height: parent.height - 208; radius: 12
                        color: cCardBg
                        border.color: cDividerStrong
                        border.width: 1
                        clip: true

                        Flickable {
                            anchors.fill: parent
                            anchors.margins: 16
                            contentWidth: width
                            contentHeight: usbOutTxt.height
                            clip: true
                            boundsBehavior: Flickable.StopAtBounds

                            Text {
                                id: usbOutTxt
                                width: parent.width
                                textFormat: Text.PlainText
                                wrapMode: Text.WrapAnywhere
                                text: usbRunOutput
                                color: cText
                                font.family: monoFont.name.length ? monoFont.name : "monospace"
                                font.pixelSize: 18
                            }
                        }
                    }
                }
            }

            // -----------------------------------------------------------------
            // SUBTAB 3: CUSTOM BOOT LOGO / ANIMATION (from gen5w-n-studio)
            // -----------------------------------------------------------------
            Item {
                visible: toolsSubTab === 3
                x: 0; y: 68; width: parent.width; height: parent.height - 68

                // Left OOTB Radio Preset List (x: 0..760)
                ListView {
                    id: bootLogoList
                    x: 0; y: 0; width: 760; height: parent.height
                    clip: true
                    model: bootLogoPresets

                    delegate: Rectangle {
                        width: bootLogoList.width; height: 84
                        property bool isUsbRow: modelData.id === "usb"
                        property bool usbAvail: bootLogoUsbMp4.length > 0 || bootLogoCachedBytes > 0
                        property bool sel: appRoot.bootLogoPreset === modelData.id
                        color: blRowMa.pressed ? cRowPressed : (sel ? cRailActiveBg : "transparent")

                        // Native Hyundai OEM Circular Radio Button
                        Rectangle {
                            id: blRadio
                            anchors.left: parent.left; anchors.leftMargin: 32
                            anchors.verticalCenter: parent.verticalCenter
                            width: 36; height: 36; radius: 18
                            color: "transparent"
                            border.color: parent.sel ? cAccent : cBtnBorder
                            border.width: parent.sel ? 3 : 2

                            Rectangle {
                                visible: parent.parent.sel
                                anchors.centerIn: parent
                                width: 18; height: 18; radius: 9
                                color: cAccent
                            }
                        }

                        Column {
                            anchors.left: blRadio.right; anchors.leftMargin: 22
                            anchors.right: parent.right; anchors.rightMargin: 24
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: 2

                            Text {
                                width: parent.width
                                elide: Text.ElideRight
                                text: tr(modelData.it, modelData.en, modelData.fr)
                                color: parent.parent.sel ? cAccent : cTextStrong
                                font.family: parent.parent.sel ? "HKMC_FONT_B" : "HKMC_FONT_R"
                                font.pixelSize: 27
                            }
                            Text {
                                width: parent.width
                                elide: Text.ElideMiddle
                                textFormat: Text.PlainText
                                text: parent.parent.isUsbRow
                                      ? (bootLogoUsbMp4.length > 0
                                         ? ("USB: " + bootLogoUsbMp4)
                                         : (bootLogoCachedBytes > 0
                                            ? (tr("In cache: custom_boot.mp4 (", "Cached: custom_boot.mp4 (", "En cache : custom_boot.mp4 (") + formatBytes(bootLogoCachedBytes) + ")")
                                            : tr("Inserisci USB con file .mp4 (< 50 MB)", "Insert USB stick with .mp4 (< 50 MB)", "Insérez une clé USB avec un .mp4 (< 50 Mo)")))
                                      : modelData.sub
                                color: (parent.parent.isUsbRow && parent.parent.usbAvail) ? cTeal : cTextSub
                                font.family: "HKMC_FONT_R"
                                font.pixelSize: 19
                            }
                        }

                        Rectangle {
                            anchors.bottom: parent.bottom; anchors.left: parent.left; anchors.right: parent.right
                            anchors.leftMargin: 32; anchors.rightMargin: 24
                            height: 1; color: cDivider
                        }

                        MouseArea {
                            id: blRowMa; anchors.fill: parent
                            onClicked: {
                                playBeep();
                                runAction(
                                    tr("Applicazione logo avvio...", "Applying boot logo...", "Application du logo de démarrage..."),
                                    "/api/bootlogo/set",
                                    "extra=" + encodeURIComponent(modelData.id)
                                );
                            }
                        }
                    }
                }

                Rectangle { x: 760; y: 0; width: 1; height: parent.height; color: cDividerStrong }

                // Right Status Card & Actions (x: 761..1540)
                Item {
                    x: 761; y: 0; width: parent.width - 761; height: parent.height

                    Column {
                        anchors.top: parent.top; anchors.topMargin: 14
                        anchors.left: parent.left; anchors.leftMargin: 32
                        anchors.right: parent.right; anchors.rightMargin: 32
                        spacing: 10

                        Text {
                            text: tr("Animazione & Logo di Avvio", "Boot Logo & Splash Animation", "Logo et animation de démarrage")
                            color: cTextStrong
                            font.family: "HKMC_FONT_B"
                            font.pixelSize: 27
                        }

                        Rectangle {
                            width: parent.width; height: 188; radius: 14
                            color: cCardBg
                            border.color: cDividerStrong
                            border.width: 1

                            Column {
                                anchors.fill: parent
                                anchors.leftMargin: 20; anchors.rightMargin: 20
                                anchors.topMargin: 12; anchors.bottomMargin: 12
                                spacing: 9

                                Repeater {
                                    model: [
                                        { k: tr("Preset attivo", "Active preset", "Préréglage actif"), v: bootLogoLabel(bootLogoPreset), hi: bootLogoPreset !== "stock" },
                                        { k: tr("Overlay bind-mount", "Bind-mount overlay", "Overlay bind-mount"), v: bootLogoMounted ? (bootLogoPreset === "usb" ? tr("Attivo (ro, tmpfs)", "Active (ro, tmpfs)", "Actif (ro, tmpfs)") : tr("Attivo (ro bind)", "Active (ro bind)", "Actif (bind ro)")) : tr("Originale (stock)", "Factory stock", "Origine constructeur"), hi: bootLogoMounted },
                                        { k: tr("Video USB rilevato", "Detected USB .mp4", ".mp4 USB détecté"), v: bootLogoUsbMp4.length ? bootLogoUsbMp4.split("/").pop() : tr("Nessuno", "None", "Aucune"), hi: bootLogoUsbMp4.length > 0 },
                                        { k: tr("Cache locale (.mp4)", "Cached custom .mp4", ".mp4 personnalisé en cache"), v: bootLogoCachedBytes > 0 ? formatBytes(bootLogoCachedBytes) : tr("Vuota", "Empty", "Vide"), hi: bootLogoCachedBytes > 0 }
                                    ]
                                    delegate: Row {
                                        width: parent ? parent.width : 0
                                        Text {
                                            width: parent.width * 0.48
                                            text: modelData.k
                                            color: cTextSub
                                            font.family: "HKMC_FONT_R"; font.pixelSize: 21
                                            elide: Text.ElideRight
                                        }
                                        Text {
                                            width: parent.width * 0.52
                                            horizontalAlignment: Text.AlignRight
                                            textFormat: Text.PlainText
                                            text: modelData.v
                                            color: modelData.hi ? cAccent : cTextStrong
                                            font.family: modelData.hi ? "HKMC_FONT_B" : "HKMC_FONT_R"
                                            font.pixelSize: 21
                                            elide: Text.ElideMiddle
                                        }
                                    }
                                }
                            }
                        }

                        Text {
                            width: parent.width
                            text: tr(
                                "Sovrascrive /app/bin/hyundaiENew.mp4 in sola lettura prima di ApplicationLauncher (zero scritture su '/'). I file .mp4 da USB vengono validati (header MP4, < 50 MB) e copiati su tmpfs.",
                                "Overrides /app/bin/hyundaiENew.mp4 via read-only bind-mount before ApplicationLauncher (zero writes to '/'). Custom USB .mp4 files are header-validated (< 50 MB) and staged on tmpfs.",
                                "Remplace /app/bin/hyundaiENew.mp4 par un bind-mount en lecture seule avant ApplicationLauncher (aucune écriture sur '/'). L'en-tête des .mp4 USB personnalisés est vérifié (< 50 Mo) et ils sont chargés en tmpfs."
                            )
                            color: cText
                            font.family: "HKMC_FONT_R"
                            font.pixelSize: 18
                            lineHeight: 1.2
                            wrapMode: Text.WordWrap
                        }
                    }

                    Row {
                        anchors.left: parent.left; anchors.leftMargin: 32
                        anchors.right: parent.right; anchors.rightMargin: 32
                        anchors.bottom: parent.bottom; anchors.bottomMargin: 22
                        spacing: 12

                        Rectangle {
                            width: (parent.width - 24) * 0.44; height: 62; radius: 14
                            color: blUsbMa.pressed ? "#0089C2" : cAccent
                            Text {
                                anchors.centerIn: parent
                                text: tr("Importa .mp4 da USB", "Import USB .mp4", "Importer .mp4 USB")
                                color: "#FFFFFF"
                                font.family: "HKMC_FONT_B"; font.pixelSize: 22
                            }
                            MouseArea {
                                id: blUsbMa; anchors.fill: parent
                                onClicked: {
                                    playBeep();
                                    runAction(
                                        tr("Importazione video USB...", "Importing USB boot video...", "Import de la vidéo de démarrage USB..."),
                                        "/api/bootlogo/set", "extra=usb"
                                    );
                                }
                            }
                        }

                        Rectangle {
                            width: (parent.width - 24) * 0.26; height: 62; radius: 14
                            color: blRefMa.pressed ? cBtnPressed : cBtnBg
                            border.color: cBtnBorder; border.width: 1
                            Text {
                                anchors.centerIn: parent
                                text: tr("Cerca USB", "Scan USB", "Scanner USB")
                                color: cText
                                font.family: "HKMC_FONT_R"; font.pixelSize: 22
                            }
                            MouseArea {
                                id: blRefMa; anchors.fill: parent
                                onClicked: { playBeep(); fetchStatus(); showToast(tr("Chiavetta USB scansionata.", "USB drive rescanned.", "Clé USB analysée."), false); }
                            }
                        }

                        Rectangle {
                            width: (parent.width - 24) * 0.30; height: 62; radius: 14
                            color: blResMa.pressed ? cBtnPressed : cBtnBg
                            border.color: bootLogoPreset !== "stock" ? cDanger : cBtnBorder; border.width: 1
                            Text {
                                anchors.centerIn: parent
                                text: tr("Ripristina Stock", "Restore Stock", "Rétablir origine")
                                color: bootLogoPreset !== "stock" ? cDanger : cText
                                font.family: "HKMC_FONT_R"; font.pixelSize: 22
                            }
                            MouseArea {
                                id: blResMa; anchors.fill: parent
                                onClicked: {
                                    playBeep();
                                    runAction(
                                        tr("Ripristino animazione stock...", "Restoring factory animation...", "Rétablissement de l'animation d'origine..."),
                                        "/api/bootlogo/restore", ""
                                    );
                                }
                            }
                        }
                    }
                }
            }
        }

        // =====================================================================
        // TAB 5: SETTINGS (OOTB Hyundai Language Radio List + App Info)
        // =====================================================================
        Item {
            visible: appRoot.currentTab === 5
            anchors.fill: parent

            // Left Settings Column (x: 0..950)
            Column {
                x: 0; y: 0; width: 950; height: parent.height

                // Section Title
                Item {
                    width: parent.width; height: 76
                    Text {
                        anchors.left: parent.left; anchors.leftMargin: 36
                        anchors.verticalCenter: parent.verticalCenter
                        text: tr("Lingua / Language", "Language / Lingua", "Langue / Language")
                        color: cTextSub
                        font.family: "HKMC_FONT_B"
                        font.pixelSize: 26
                    }
                    Rectangle {
                        anchors.bottom: parent.bottom; anchors.left: parent.left; anchors.right: parent.right
                        anchors.leftMargin: 32; anchors.rightMargin: 32
                        height: 1; color: cDividerStrong
                    }
                }

                // Language Option 1: Italiano
                Rectangle {
                    width: parent.width; height: 112
                    property bool selected: appLang === "it"
                    color: langItMa.pressed ? cRowPressed : "transparent"

                    // Hyundai OEM Radio Button
                    Rectangle {
                        id: radioIt
                        anchors.left: parent.left; anchors.leftMargin: 36
                        anchors.verticalCenter: parent.verticalCenter
                        width: 40; height: 40; radius: 20
                        color: "transparent"
                        border.color: parent.selected ? cAccent : cBtnBorder
                        border.width: parent.selected ? 3 : 2

                        Rectangle {
                            visible: parent.parent.selected
                            anchors.centerIn: parent
                            width: 20; height: 20; radius: 10
                            color: cAccent
                        }
                    }

                    Column {
                        anchors.left: radioIt.right; anchors.leftMargin: 24
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 2
                        Text {
                            text: "Italiano"
                            color: parent.parent.selected ? cAccent : cTextStrong
                            font.family: parent.parent.selected ? "HKMC_FONT_B" : "HKMC_FONT_R"
                            font.pixelSize: 34
                        }
                        Text {
                            text: "Italian"
                            color: cTextSub
                            font.family: "HKMC_FONT_R"
                            font.pixelSize: 22
                        }
                    }

                    Rectangle {
                        anchors.bottom: parent.bottom; anchors.left: parent.left; anchors.right: parent.right
                        anchors.leftMargin: 32; anchors.rightMargin: 32
                        height: 1; color: cDivider
                    }

                    MouseArea {
                        id: langItMa; anchors.fill: parent
                        onClicked: { playBeep(); setLanguage("it"); }
                    }
                }

                // Language Option 2: English
                Rectangle {
                    width: parent.width; height: 112
                    property bool selected: appLang === "en"
                    color: langEnMa.pressed ? cRowPressed : "transparent"

                    Rectangle {
                        id: radioEn
                        anchors.left: parent.left; anchors.leftMargin: 36
                        anchors.verticalCenter: parent.verticalCenter
                        width: 40; height: 40; radius: 20
                        color: "transparent"
                        border.color: parent.selected ? cAccent : cBtnBorder
                        border.width: parent.selected ? 3 : 2

                        Rectangle {
                            visible: parent.parent.selected
                            anchors.centerIn: parent
                            width: 20; height: 20; radius: 10
                            color: cAccent
                        }
                    }

                    Column {
                        anchors.left: radioEn.right; anchors.leftMargin: 24
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 2
                        Text {
                            text: "English"
                            color: parent.parent.selected ? cAccent : cTextStrong
                            font.family: parent.parent.selected ? "HKMC_FONT_B" : "HKMC_FONT_R"
                            font.pixelSize: 34
                        }
                        Text {
                            text: "Inglese"
                            color: cTextSub
                            font.family: "HKMC_FONT_R"
                            font.pixelSize: 22
                        }
                    }

                    Rectangle {
                        anchors.bottom: parent.bottom; anchors.left: parent.left; anchors.right: parent.right
                        anchors.leftMargin: 32; anchors.rightMargin: 32
                        height: 1; color: cDivider
                    }

                    MouseArea {
                        id: langEnMa; anchors.fill: parent
                        onClicked: { playBeep(); setLanguage("en"); }
                    }
                }

                // Language Option 3: Français
                Rectangle {
                    width: parent.width; height: 112
                    property bool selected: appLang === "fr"
                    color: langFrMa.pressed ? cRowPressed : "transparent"

                    Rectangle {
                        id: radioFr
                        anchors.left: parent.left; anchors.leftMargin: 36
                        anchors.verticalCenter: parent.verticalCenter
                        width: 40; height: 40; radius: 20
                        color: "transparent"
                        border.color: parent.selected ? cAccent : cBtnBorder
                        border.width: parent.selected ? 3 : 2

                        Rectangle {
                            visible: parent.parent.selected
                            anchors.centerIn: parent
                            width: 20; height: 20; radius: 10
                            color: cAccent
                        }
                    }

                    Column {
                        anchors.left: radioFr.right; anchors.leftMargin: 24
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 2
                        Text {
                            text: "Français"
                            color: parent.parent.selected ? cAccent : cTextStrong
                            font.family: parent.parent.selected ? "HKMC_FONT_B" : "HKMC_FONT_R"
                            font.pixelSize: 34
                        }
                        Text {
                            text: "French"
                            color: cTextSub
                            font.family: "HKMC_FONT_R"
                            font.pixelSize: 22
                        }
                    }

                    Rectangle {
                        anchors.bottom: parent.bottom; anchors.left: parent.left; anchors.right: parent.right
                        anchors.leftMargin: 32; anchors.rightMargin: 32
                        height: 1; color: cDividerStrong
                    }

                    MouseArea {
                        id: langFrMa; anchors.fill: parent
                        onClicked: { playBeep(); setLanguage("fr"); }
                    }
                }

                // App & System Info Row
                Item {
                    width: parent.width; height: 140

                    Column {
                        anchors.left: parent.left; anchors.leftMargin: 36
                        anchors.right: parent.right; anchors.rightMargin: 36
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 6

                        Text {
                            text: tr("Informazioni sistema", "System Information", "Informations système")
                            color: cTextStrong
                            font.family: "HKMC_FONT_B"
                            font.pixelSize: 28
                        }
                        Text {
                            text: "IONIQ Control v2.0  ·  " + (sysFwVersion ? sysFwVersion : "Gen5W_L") + "  ·  Host: " + sysHostname
                            color: cTextSub
                            font.family: "HKMC_FONT_R"
                            font.pixelSize: 23
                        }
                        Text {
                            text: tr("Tema attivo: ", "Active theme: ", "Thème actif : ") + (isDay ? tr("Giorno (automatico)", "Day (automatic)", "Jour (automatique)") : tr("Notte (automatico)", "Night (automatic)", "Nuit (automatique)")) + "  ·  Backend: " + (backendOnline ? "127.0.0.1:8787 OK" : "Offline")
                            color: cTextSub
                            font.family: "HKMC_FONT_R"
                            font.pixelSize: 22
                        }
                    }
                }
            }

            // Vertical divider
            Rectangle {
                x: 950; y: 0; width: 1; height: parent.height
                color: cDivider
            }

            // Right Contextual Description Pane
            Item {
                x: 951; y: 0; width: 589; height: parent.height

                Column {
                    anchors.top: parent.top; anchors.topMargin: 36
                    anchors.left: parent.left; anchors.leftMargin: 36
                    anchors.right: parent.right; anchors.rightMargin: 36
                    spacing: 18

                    Text {
                        text: tr("Preferenze dell'app", "App Preferences", "Préférences de l'app")
                        color: cTextStrong
                        font.family: "HKMC_FONT_B"
                        font.pixelSize: 30
                    }

                    Text {
                        width: parent.width
                        text: tr(
                            "Seleziona la lingua dell'interfaccia di IONIQ Control.\n\nLa scelta viene salvata in /rw_data/ioniqapp/settings.conf, si applica subito a tutte le schermate e alla tastiera touch, e viene mantenuta dopo il riavvio.",
                            "Select the display language for IONIQ Control.\n\nYour preference is saved in /rw_data/ioniqapp/settings.conf, applies immediately to all screens and the touch keyboard, and persists across reboots.",
                            "Sélectionnez la langue d'affichage d'IONIQ Control.\n\nVotre choix est enregistré dans /rw_data/ioniqapp/settings.conf, s'applique immédiatement à tous les écrans et au clavier tactile, et est conservé après redémarrage."
                        )
                        color: cText
                        font.family: "HKMC_FONT_R"
                        font.pixelSize: 23
                        lineHeight: 1.28
                        wrapMode: Text.WordWrap
                    }
                }
            }
        }
    }

    // =========================================================================
    // FULL-WIDTH OOTB TOUCH KEYBOARD OVERLAY
    // =========================================================================
    Rectangle {
        visible: kbVisible
        anchors.fill: parent
        color: isDay ? "#99202830" : "#B8000000"
        z: 200

        MouseArea {
            anchors.fill: parent
            onClicked: {}
        }

        TouchKeyboard {
            id: touchKb
            isDay: appRoot.isDay
            lang: appRoot.appLang
            x: 36; y: 104
            width: 1848
            height: 598
            onKeyBeep: appRoot.playBeep()
            onCancelled: {
                kbVisible = false;
            }
            onAccepted: {
                if (kbFlow === "connect_psk") {
                    kbVisible = false;
                    connectToNetwork(pendingSsid, value, false);
                } else if (kbFlow === "manual_ssid") {
                    pendingSsid = value;
                    kbFlow = "manual_psk";
                    touchKb.title = tr("Password Wi-Fi (opzionale)", "Wi-Fi Password (optional)", "Mot de passe Wi-Fi (facultatif)");
                    touchKb.subtitle = tr("Passo 2/2: rete '", "Step 2/2: network '", "Étape 2/2 : réseau '") + pendingSsid + tr("' (vuoto per rete aperta)", "' (leave empty for open)", "' (laisser vide si ouvert)");
                    touchKb.passwordMode = true;
                    touchKb.showPassword = false;
                    touchKb.allowEmpty = true;
                    touchKb.minLength = 8;
                    touchKb.maxLength = 63;
                    touchKb.allowHex64 = true;
                    touchKb.confirmLabel = tr("Connetti", "Connect", "Connecter");
                    touchKb.text = "";
                    touchKb.shifted = false;
                    touchKb.capsLock = false;
                    touchKb.symbolMode = false;
                } else if (kbFlow === "manual_psk") {
                    kbVisible = false;
                    connectToNetwork(pendingSsid, value, false);
                } else if (kbFlow === "can_marker") {
                    kbVisible = false;
                    runAction(
                        tr("Salvataggio marker...", "Stamping marker...", "Insertion du marqueur..."),
                        "/api/canlog/mark",
                        "extra=" + encodeURIComponent(value),
                        function() { refreshCanPreview(); }
                    );
                }
            }
        }
    }

    // =========================================================================
    // OEM-STYLED REBOOT CONFIRMATION POPUP
    // =========================================================================
    Rectangle {
        visible: rebootModalVisible
        anchors.fill: parent
        color: isDay ? "#88202830" : "#B8000000"
        z: 250

        MouseArea { anchors.fill: parent; onClicked: {} }

        Rectangle {
            width: 820; height: 320; radius: 18
            anchors.centerIn: parent
            anchors.verticalCenterOffset: 35
            color: cBg
            border.color: cDividerStrong
            border.width: 2

            Column {
                anchors.fill: parent
                anchors.margins: 34
                spacing: 20

                Text {
                    text: tr("Riavviare il sistema?", "Reboot head unit?", "Redémarrer le système multimédia ?")
                    color: cTextStrong
                    font.family: "HKMC_FONT_B"; font.pixelSize: 34
                }
                Text {
                    width: parent.width
                    text: tr(
                        "L'unita eseguira un riavvio pulito. Di norma non e necessario per passare tra CarPlay Wireless, Wi-Fi e SSH.",
                        "The head unit will perform a clean reboot. Normally not required to switch between Wireless CarPlay, Wi-Fi and SSH.",
                        "Le système multimédia va redémarrer proprement. Ce n'est normalement pas nécessaire pour basculer entre CarPlay sans fil, Wi-Fi et SSH."
                    )
                    color: cText
                    font.family: "HKMC_FONT_R"; font.pixelSize: 25
                    wrapMode: Text.WordWrap
                }

                Row {
                    width: parent.width
                    spacing: 18

                    Rectangle {
                        width: (parent.width - 18) / 2; height: 74; radius: 14
                        color: rbNoMa.pressed ? cBtnPressed : cBtnBg
                        border.color: cBtnBorder; border.width: 1
                        Text { anchors.centerIn: parent; text: tr("Annulla", "Cancel", "Annuler"); color: cText; font.family: "HKMC_FONT_R"; font.pixelSize: 28 }
                        MouseArea {
                            id: rbNoMa; anchors.fill: parent
                            onClicked: { playBeep(); rebootModalVisible = false; }
                        }
                    }

                    Rectangle {
                        width: (parent.width - 18) / 2; height: 74; radius: 14
                        color: rbYesMa.pressed ? "#A62E2E" : cDanger
                        Text { anchors.centerIn: parent; text: tr("Riavvia ora", "Reboot now", "Redémarrer"); color: "#FFFFFF"; font.family: "HKMC_FONT_B"; font.pixelSize: 28 }
                        MouseArea {
                            id: rbYesMa; anchors.fill: parent
                            onClicked: {
                                playBeep();
                                rebootModalVisible = false;
                                runAction(tr("Riavvio in corso...", "Rebooting...", "Redémarrage..."), "/api/system/reboot", "");
                            }
                        }
                    }
                }
            }
        }
    }

    // =========================================================================
    // OEM BUSY POPUP
    // =========================================================================
    Rectangle {
        visible: busy
        anchors.fill: parent
        color: isDay ? "#77202830" : "#A0000000"
        z: 300

        MouseArea { anchors.fill: parent; onClicked: {} }

        Rectangle {
            width: 640; height: 154; radius: 18
            anchors.centerIn: parent
            anchors.verticalCenterOffset: 35
            color: cBg
            border.color: cDividerStrong
            border.width: 2

            Column {
                anchors.centerIn: parent
                spacing: 10
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: busyLabel || tr("Attendere...", "Please wait...", "Veuillez patienter...")
                    color: cTextStrong
                    font.family: "HKMC_FONT_B"; font.pixelSize: 30
                }
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: tr("Operazione in corso sull'unita...", "Running on head unit...", "Exécution sur le système multimédia...")
                    color: cAccent
                    font.family: "HKMC_FONT_R"; font.pixelSize: 23
                }
            }
        }
    }
}
