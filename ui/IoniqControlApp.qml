import QtQuick 2.3
import HMIEVENTS 1.0

/*
 * IoniqControlApp.qml - Native OOTB Hyundai Gen5W eco3.0 styled app (1920x720, Qt 5.4).
 * Matches Hyundai's stock Settings/EV design language:
 *   - Auto-adapts live to Day (#GUI_DAY) and Night (#GUI_NIGHT) themes
 *   - Uses genuine Hyundai fonts (HKMC_FONT_R / HKMC_FONT_B) and OEM beep feedback
 *   - Authentic 90px OEM Title Bar + 380px Left Category Rail + Split Settings View
 *   - Built-in Settings tab with persistent Italiano / English language switch
 * Pure QtQuick 2.3 + ES5 JavaScript.
 */
Rectangle {
    id: appRoot
    width: 1920
    height: 720

    // Live Day / Night detection straight from AppHomeModel
    property bool isDay: (typeof AppHomeModel !== "undefined" && AppHomeModel.dayLightSuffix === "#GUI_DAY")

    // Language ("it" | "en") persisted in /rw_data/ioniqapp/settings.conf
    property string appLang: "it"
    function tr(itText, enText) {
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
    property int currentTab: 0          // 0=CarPlay & SSH, 1=Wi-Fi Details, 2=Wi-Fi Networks, 3=Settings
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
    property bool sshRunning: false
    property int sshPort: 2222
    property bool sshBinPresent: true
    property string sshIp: ""
    property string sshCmd: ""

    property bool confirmSkipEnabled: false
    property bool confirmSkipBound: false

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
        if (!wifiHasRadio || wifiMode === "no_radio") return tr("Nessuna radio Wi-Fi", "No Wi-Fi radio");
        if (wifiMode === "ap") return wifiFreq > 0 ? ("CarPlay AP (" + bandLabel(wifiFreq) + ")") : "CarPlay AP";
        if (wifiMode === "client") return tr("Client Wi-Fi", "Wi-Fi Client");
        return tr("Disconnesso", "Disconnected");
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
                        finish(tr("Risposta JSON non valida", "Invalid JSON response"), null);
                    }
                } else {
                    finish(tr("Backend non raggiungibile (HTTP ", "Backend unreachable (HTTP ") + xhr.status + ")", null);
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
            if (fn) fn(tr("Timeout richiesta backend", "Backend request timed out"), null);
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
            if (fn) fn(tr("Timeout scansione Wi-Fi", "Wi-Fi scan timed out"), null);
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
                appLang = (d.settings.lang === "en") ? "en" : "it";
            }
            if (d.confirm) {
                confirmSkipEnabled = !!d.confirm.skip_enabled;
                confirmSkipBound = !!d.confirm.bound;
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
                showToast((d && d.message) ? d.message : tr("Operazione fallita", "Operation failed"), true);
            } else {
                showToast(customSuccessMsg || d.message || tr("Operazione completata", "Done"), false);
            }
            fetchStatus();
            if (afterCb) afterCb(err, d);
        }, "action", tmo);
    }

    function setLanguage(langCode) {
        if (busy || (langCode !== "it" && langCode !== "en")) return;
        appLang = langCode;
        runAction(
            langCode === "en" ? "Saving language..." : "Salvataggio lingua...",
            "/api/settings/lang",
            "lang=" + langCode,
            null,
            langCode === "en" ? "Language set to English." : "Lingua impostata su Italiano."
        );
    }

    function scanWifi() {
        if (scanInProgress || isDestroyed) return;
        scanInProgress = true;
        apiRequest("GET", "/api/wifi/scan", null, function(err, d) {
            scanInProgress = false;
            if (err || !d) {
                showToast(err || tr("Errore scansione Wi-Fi", "Wi-Fi scan error"), true);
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
                showToast(d.message || tr("Errore scansione Wi-Fi", "Wi-Fi scan failed"), true);
            } else if (d.ap_active) {
                showToast(tr("CarPlay AP attivo su wlan0. Spegni AP per cercare reti Wi-Fi.", "CarPlay AP is active on wlan0. Pause AP to scan Wi-Fi."), false);
            } else if (scanModel.count === 0) {
                showToast(tr("Nessuna rete trovata. Riprova tra 2 secondi.", "No networks found. Try again in a moment."), false);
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
            tr("Connessione a ", "Connecting to ") + ssid + "...",
            "/api/wifi/connect",
            body,
            function(err, d) {
                fetchSavedWifi();
                if (d && d.ok) {
                    showToast(tr("Connesso a ", "Connected to ") + ssid + (d.ipv4 ? (" (" + d.ipv4 + ")") : ""), false);
                } else if (d && useSaved && (d.error === "assoc_failed" || d.error === "missing_psk")) {
                    openPasswordKeyboard(ssid);
                }
            }
        );
    }

    function openPasswordKeyboard(ssid) {
        pendingSsid = ssid;
        kbFlow = "connect_psk";
        touchKb.title = tr("Password Wi-Fi", "Wi-Fi Password");
        touchKb.subtitle = tr("Rete: ", "Network: ") + ssid;
        touchKb.passwordMode = true;
        touchKb.showPassword = false;
        touchKb.allowEmpty = false;
        touchKb.minLength = 8;
        touchKb.maxLength = 63;
        touchKb.allowHex64 = true;
        touchKb.confirmLabel = tr("Connetti", "Connect");
        touchKb.text = "";
        touchKb.shifted = false;
        touchKb.capsLock = false;
        touchKb.symbolMode = false;
        kbVisible = true;
    }

    function openManualSsidKeyboard() {
        pendingSsid = "";
        kbFlow = "manual_ssid";
        touchKb.title = tr("Connetti a rete manuale", "Join Hidden / Manual Network");
        touchKb.subtitle = tr("Passo 1/2: nome rete (SSID)", "Step 1/2: network name (SSID)");
        touchKb.passwordMode = false;
        touchKb.showPassword = true;
        touchKb.allowEmpty = false;
        touchKb.minLength = 1;
        touchKb.maxLength = 32;
        touchKb.allowHex64 = false;
        touchKb.confirmLabel = tr("Avanti", "Next");
        touchKb.text = "";
        touchKb.shifted = false;
        touchKb.capsLock = false;
        touchKb.symbolMode = false;
        kbVisible = true;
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
                    text: cpRebootPending ? tr("Riavvia (richiesto)", "Reboot (required)") : tr("Riavvia", "Reboot")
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
                      ? tr("Servizio offline", "Service offline")
                      : (wifiConnected ? (wifiSsid + (wifiIpv4 ? (" · " + wifiIpv4) : "")) : tr("Wi-Fi disconnesso", "Wi-Fi disconnected"))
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
    // LEFT CATEGORY MENU (x: 0..380, y: 180..720) — 4 OOTB Hyundai Tabs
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
                    { title: "CarPlay & SSH", sub: tr("Connessioni wireless", "Wireless & remote access") },
                    { title: tr("Dettagli Wi-Fi", "Wi-Fi Details"), sub: tr("IP, segnale e canale", "IP, signal & channel") },
                    { title: tr("Reti Wi-Fi", "Wi-Fi Networks"), sub: tr("Cerca e connetti", "Scan & connect") },
                    { title: tr("Impostazioni", "Settings"), sub: tr("Lingua e info app", "Language & app info") }
                ]
                delegate: Rectangle {
                    width: 378
                    height: 112
                    property bool active: appRoot.currentTab === index
                    color: tabMa.pressed ? cRowPressed : (active ? cRailActiveBg : "transparent")

                    Column {
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.left: parent.left; anchors.leftMargin: 32
                        anchors.right: parent.right; anchors.rightMargin: 20
                        spacing: 3

                        Text {
                            text: modelData.title
                            color: parent.parent.active ? cAccent : cText
                            font.family: parent.parent.active ? "HKMC_FONT_B" : "HKMC_FONT_R"
                            font.pixelSize: 33
                            elide: Text.ElideRight
                            width: parent.width
                        }
                        Text {
                            text: modelData.sub
                            color: parent.parent.active ? cAccent : cTextSub
                            opacity: parent.parent.active ? 0.85 : 1.0
                            font.family: "HKMC_FONT_R"
                            font.pixelSize: 21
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
                            if (index === 2) {
                                fetchSavedWifi();
                                if (scanModel.count === 0) scanWifi();
                            }
                        }
                    }
                }
            }
        }

        Text {
            anchors.left: parent.left; anchors.leftMargin: 32
            anchors.bottom: parent.bottom; anchors.bottomMargin: 20
            text: (mockMode ? "VM Mock · " : "Gen5W_L · ") + "Uptime " + formatUptime(sysUptime)
            color: cTextSub
            font.family: "HKMC_FONT_R"
            font.pixelSize: 21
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
        // TAB 0: CARPLAY & SSH
        // =====================================================================
        Item {
            visible: appRoot.currentTab === 0
            anchors.fill: parent

            Column {
                x: 0; y: 0; width: 950; height: parent.height

                // Row 1: CarPlay Wireless (Live Toggle)
                Rectangle {
                    width: parent.width; height: 108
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
                                  ? (tr("AP attivo (", "AP active (") + cpApSsid + (wifiFreq > 0 ? (" · " + bandLabel(wifiFreq)) : "") + tr(") — tocca per mettere in pausa", ") — tap to pause"))
                                  : (cpStarting
                                     ? tr("Avvio AP CarPlay in corso...", "Starting CarPlay AP...")
                                     : (cpWiredboot
                                        ? tr("Modalita wiredboot attiva — tocca per riattivare CarPlay Wireless", "Wiredboot mode active — tap to resume Wireless CarPlay")
                                        : tr("In pausa — tocca per avviare AP e iap2bt senza riavvio", "Paused — tap to resume AP & iap2bt without reboot")))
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
                                    tr("Arresto CarPlay AP (live)...", "Pausing CarPlay AP (live)..."),
                                    "/api/carplay/live-off", "", null,
                                    tr("CarPlay AP in pausa (nessun riavvio). wlan0 libero per Wi-Fi!", "CarPlay AP paused (no reboot). wlan0 ready for Wi-Fi!")
                                );
                            } else {
                                runAction(
                                    tr("Avvio CarPlay Wireless (live)...", "Starting CarPlay Wireless (live)..."),
                                    "/api/carplay/live-on", "", null,
                                    cpShimLoaded
                                        ? tr("CarPlay Wireless attivo LIVE (nessun riavvio!).", "CarPlay Wireless active LIVE (no reboot!).")
                                        : tr("AP CarPlay avviato. Riavvia una volta per audio AAC.", "CarPlay AP started. Reboot once for AAC audio.")
                                );
                            }
                        }
                    }
                }

                // Row 2: CarPlay Autostart at boot
                Rectangle {
                    width: parent.width; height: 106
                    color: rowBootMa.pressed ? cRowPressed : "transparent"

                    Column {
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.left: parent.left; anchors.leftMargin: 36
                        anchors.right: bootSwitch.left; anchors.rightMargin: 24
                        spacing: 4

                        Text {
                            text: tr("Avvio automatico CarPlay al boot", "CarPlay auto-start on boot")
                            color: cTextStrong
                            font.family: "HKMC_FONT_R"
                            font.pixelSize: 32
                        }
                        Text {
                            text: cpShimLoaded
                                  ? tr("Shim audio AAC attivo — puoi alternare CarPlay e Wi-Fi/SSH senza riavvio", "AAC audio shim loaded — switch CarPlay & Wi-Fi/SSH without reboot")
                                  : tr("Auto avviata senza shim AAC: attiva e riavvia una volta per l'audio", "Booted without AAC shim: enable and reboot once for wireless audio")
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
                                    tr("Disattivazione avvio al boot...", "Disabling boot auto-start..."),
                                    "/api/carplay/autostart-off", "", null,
                                    tr("Avvio automatico CarPlay al boot: DISATTIVO.", "CarPlay boot auto-start: OFF.")
                                );
                            } else {
                                runAction(
                                    tr("Attivazione avvio al boot...", "Enabling boot auto-start..."),
                                    "/api/carplay/autostart-on", "", null,
                                    tr("Avvio automatico CarPlay al boot: ATTIVO.", "CarPlay boot auto-start: ON.")
                                );
                            }
                        }
                    }
                }

                // Row 3: Auto-Confirm Safety Disclaimer on boot
                Rectangle {
                    width: parent.width; height: 106
                    color: rowConfMa.pressed ? cRowPressed : "transparent"

                    Column {
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.left: parent.left; anchors.leftMargin: 36
                        anchors.right: confSwitch.left; anchors.rightMargin: 24
                        spacing: 4

                        Text {
                            text: tr("Salta avviso sicurezza al boot", "Auto-confirm safety disclaimer")
                            color: cTextStrong
                            font.family: "HKMC_FONT_R"
                            font.pixelSize: 32
                        }
                        Text {
                            text: confirmSkipEnabled
                                  ? tr("Attivo — conferma automaticamente il profilo all'avvio", "Enabled — automatically confirms driver profile on boot")
                                  : tr("Disattivo — mostra la schermata Confirm originale all'avvio", "Disabled — shows stock Confirm screen on boot")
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
                                    tr("Disattivazione auto-conferma...", "Disabling auto-confirm..."),
                                    "/api/confirm/disable", "", null,
                                    tr("Auto-conferma disattivata (avviso originale ripristinato).", "Auto-confirm disabled (stock disclaimer restored).")
                                );
                            } else {
                                runAction(
                                    tr("Attivazione auto-conferma...", "Enabling auto-confirm..."),
                                    "/api/confirm/enable", "", null,
                                    tr("Auto-conferma attivata per ogni avvio!", "Auto-confirm enabled for every boot!")
                                );
                            }
                        }
                    }
                }

                // Row 4: SSH Access
                Rectangle {
                    width: parent.width; height: 108
                    color: rowSshMa.pressed ? cRowPressed : "transparent"

                    Column {
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.left: parent.left; anchors.leftMargin: 36
                        anchors.right: sshSwitch.left; anchors.rightMargin: 24
                        spacing: 4

                        Text {
                            text: tr("Accesso SSH (Dropbear :", "SSH Access (Dropbear :") + sshPort + ")"
                            color: cTextStrong
                            font.family: "HKMC_FONT_R"
                            font.pixelSize: 32
                        }
                        Text {
                            text: sshRunning
                                  ? ((wifiIpv4.length > 0 || sshIp.length > 0)
                                     ? ("ssh -p " + sshPort + " sinon@" + (wifiIpv4.length > 0 ? wifiIpv4 : sshIp))
                                     : tr("SSH attivo (:2222) — collega Wi-Fi o avvia CarPlay AP per ottenere l'IP", "SSH running (:2222) — join Wi-Fi or start CarPlay AP for an IP"))
                                  : tr("Server SSH spento — funziona anche insieme a CarPlay AP", "SSH server stopped — also works alongside CarPlay AP")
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
                                    tr("Arresto Dropbear SSH...", "Stopping Dropbear SSH..."),
                                    "/api/ssh/disable", "", null,
                                    tr("Dropbear SSH disattivato.", "Dropbear SSH disabled.")
                                );
                            } else {
                                runAction(
                                    tr("Avvio Dropbear SSH...", "Starting Dropbear SSH..."),
                                    "/api/ssh/enable", "", null,
                                    tr("Dropbear SSH attivo sulla porta 2222.", "Dropbear SSH enabled on port 2222.")
                                );
                            }
                        }
                    }
                }

                // Row 5: Quick link to Wi-Fi Networks
                Rectangle {
                    width: parent.width; height: 108
                    color: rowWifiMa.pressed ? cRowPressed : "transparent"

                    Column {
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.left: parent.left; anchors.leftMargin: 36
                        anchors.right: wifiArrow.left; anchors.rightMargin: 24
                        spacing: 4

                        Text {
                            text: tr("Connessioni Wi-Fi", "Wi-Fi Connections")
                            color: cTextStrong
                            font.family: "HKMC_FONT_R"
                            font.pixelSize: 32
                        }
                        Text {
                            text: wifiConnected
                                  ? (wifiSsid + "  ·  " + wifiModeLabel() + (wifiIpv4 ? ("  ·  " + wifiIpv4) : ""))
                                  : tr("Nessuna rete connessa — tocca per cercare reti Wi-Fi", "Not connected — tap to scan Wi-Fi networks")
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
                            appRoot.currentTab = 2;
                            fetchSavedWifi();
                            scanWifi();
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
                                text: wifiConnected ? wifiSsid : tr("Wi-Fi disconnesso", "Wi-Fi disconnected")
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
                                text: wifiIpv4 ? ("IP: " + wifiIpv4) : tr("Nessun indirizzo IP", "No IP address")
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
                            "SSH works alongside CarPlay AP. Pause CarPlay to join another Wi-Fi network without rebooting."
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
                                text: tr("Filtro TBT Cluster/HUD", "Cluster/HUD TBT Filter")
                                color: cTextStrong
                                font.family: "HKMC_FONT_B"; font.pixelSize: 22
                            }
                            Text {
                                text: cpHudshimEnabled
                                      ? (cpHudshimLoaded ? tr("Attivo (libhudshim caricato)", "Active (libhudshim loaded)") : tr("Abilitato al prossimo avvio", "Enabled on next boot"))
                                      : tr("Pass-through (bussola stock)", "Pass-through (stock compass)")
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
                                            tr("Disattivazione filtro TBT...", "Disabling TBT filter..."),
                                            "/api/carplay/hudshim-off", "", null,
                                            tr("Filtro TBT Cluster/HUD disattivato (pass-through live).", "Cluster/HUD TBT filter disabled (live pass-through).")
                                        );
                                    } else {
                                        runAction(
                                            tr("Attivazione filtro TBT...", "Enabling TBT filter..."),
                                            "/api/carplay/hudshim-on", "", null,
                                            tr("Filtro TBT Cluster/HUD attivato.", "Cluster/HUD TBT filter enabled.")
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
                            text: tr("Dettagli Wi-Fi", "Wi-Fi Details")
                            color: detQMa.pressed ? cAccent : cText
                            font.family: "HKMC_FONT_R"
                            font.pixelSize: 26
                        }
                        MouseArea {
                            id: detQMa; anchors.fill: parent
                            onClicked: { playBeep(); appRoot.currentTab = 1; fetchStatus(); }
                        }
                    }

                    Rectangle {
                        width: (parent.width - 14) / 2; height: 68; radius: 14
                        color: refQMa.pressed ? cBtnPressed : cBtnBg
                        border.color: refQMa.pressed ? cAccent : cBtnBorder
                        border.width: 1
                        Text {
                            anchors.centerIn: parent
                            text: tr("Aggiorna stato", "Refresh")
                            color: refQMa.pressed ? cAccent : cText
                            font.family: "HKMC_FONT_R"
                            font.pixelSize: 26
                        }
                        MouseArea {
                            id: refQMa; anchors.fill: parent
                            onClicked: { playBeep(); fetchStatus(); showToast(tr("Stato aggiornato.", "Status refreshed."), false); }
                        }
                    }
                }
            }
        }

        // =====================================================================
        // TAB 1: WI-FI DETAILS
        // =====================================================================
        Item {
            visible: appRoot.currentTab === 1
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
                        text: tr("Informazioni rete Wi-Fi (", "Wi-Fi Network Info (") + wifiIface + ")"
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
                                text: tr("Aggiorna", "Refresh")
                                color: dRefMa.pressed ? cAccent : cText
                                font.family: "HKMC_FONT_R"; font.pixelSize: 25
                            }
                            MouseArea {
                                id: dRefMa; anchors.fill: parent
                                onClicked: { playBeep(); fetchStatus(); showToast(tr("Dettagli Wi-Fi aggiornati.", "Wi-Fi details refreshed."), false); }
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
                                text: wifiMode === "ap" ? tr("Spegni AP CarPlay", "Stop CarPlay AP") : tr("Disconnetti Wi-Fi", "Disconnect Wi-Fi")
                                color: cDanger
                                font.family: "HKMC_FONT_R"; font.pixelSize: 25
                            }
                            MouseArea {
                                id: dDiscMa; anchors.fill: parent
                                onClicked: {
                                    playBeep();
                                    if (wifiMode === "ap") {
                                        runAction(tr("Arresto AP CarPlay...", "Stopping CarPlay AP..."), "/api/carplay/live-off", "", null, tr("AP CarPlay spento.", "CarPlay AP stopped."));
                                    } else {
                                        runAction(tr("Disconnessione Wi-Fi...", "Disconnecting Wi-Fi..."), "/api/wifi/disconnect", "", null, tr("Wi-Fi disconnesso.", "Wi-Fi disconnected."));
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
                            { k: tr("Rete (SSID)", "Network (SSID)"), v: wifiConnected ? (wifiSsid || "-") : tr("Non connesso", "Not connected"), accent: true },
                            { k: tr("Modalita", "Mode"), v: wifiModeLabel(), accent: false },
                            { k: tr("Indirizzo IPv4", "IPv4 Address"), v: wifiIpv4 || tr("Nessuno", "None"), accent: true },
                            { k: "Gateway / Router", v: wifiGateway || "-", accent: false },
                            { k: "IPv6 Link-Local", v: wifiIpv6 || "-", accent: false },
                            { k: tr("Frequenza e canale", "Frequency & Channel"), v: wifiFreq > 0 ? (bandLabel(wifiFreq) + " · " + wifiFreq + " MHz (ch " + wifiChannel + ")") : "-", accent: false },
                            { k: tr("Segnale", "Signal"), v: wifiMode === "ap" ? (tr("AP locale · Client: ", "Local AP · Clients: ") + wifiApClients) : (wifiSignal !== 0 ? (wifiSignal + " dBm (" + wifiBars + "/4 " + tr("tacche", "bars") + ")") : "-"), accent: false },
                            { k: tr("Sicurezza e stato WPA", "Security & WPA State"), v: (wifiSecurity || "-") + " · " + (wifiWpaState || "-"), accent: false },
                            { k: "MAC / BSSID", v: (wifiMac || "-") + (wifiBssid ? (" / " + wifiBssid) : ""), accent: false },
                            { k: tr("Traffico dati (RX / TX)", "Data Traffic (RX / TX)"), v: "RX " + formatBytes(wifiRxBytes) + "  /  TX " + formatBytes(wifiTxBytes), accent: false }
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
        // TAB 2: WI-FI NETWORKS
        // =====================================================================
        Item {
            visible: appRoot.currentTab === 2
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
                        text: showSavedOnly ? tr("Reti Wi-Fi salvate", "Saved Wi-Fi Networks") : tr("Reti Wi-Fi disponibili", "Available Wi-Fi Networks")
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
                                text: showSavedOnly ? tr("Mostra scan", "Show Scan") : (tr("Salvate (", "Saved (") + savedModel.count + ")")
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
                                text: tr("+ Rete manuale", "+ Add Manually")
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
                                text: scanInProgress ? tr("Scansione...", "Scanning...") : tr("Cerca reti", "Scan")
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
                            text: tr("CarPlay AP attivo su wlan0 (", "CarPlay AP active on wlan0 (") + cpApSsid + ")"
                            color: cTextStrong
                            font.family: "HKMC_FONT_B"; font.pixelSize: 26
                        }
                        Text {
                            text: tr("Metti in pausa CarPlay AP per cercare e collegarti a un Wi-Fi (nessun riavvio).", "Pause CarPlay AP to scan and join a Wi-Fi network (no reboot).")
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
                            text: tr("Spegni AP e cerca reti", "Pause AP & Scan Wi-Fi")
                            color: "#FFFFFF"
                            font.family: "HKMC_FONT_B"; font.pixelSize: 24
                        }
                        MouseArea {
                            id: stopApScanMa; anchors.fill: parent
                            onClicked: {
                                playBeep();
                                runAction(
                                    tr("Arresto CarPlay AP (live)...", "Pausing CarPlay AP (live)..."),
                                    "/api/carplay/live-off", "",
                                    function(err, d) {
                                        if (!err && d && d.ok) {
                                            scanApBlocked = false;
                                            scanWifi();
                                        }
                                    },
                                    tr("CarPlay AP in pausa. Scansione reti in corso...", "CarPlay AP paused. Scanning networks...")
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
                                    Text { anchors.centerIn: parent; text: tr("Connessa", "Connected"); color: cTeal; font.family: "HKMC_FONT_B"; font.pixelSize: 18 }
                                }
                                Rectangle {
                                    visible: !netRow.isCurrent && netRow.isSaved
                                    width: 108; height: 30; radius: 15
                                    anchors.verticalCenter: parent.verticalCenter
                                    color: "transparent"; border.color: cAccent; border.width: 1
                                    Text { anchors.centerIn: parent; text: tr("Salvata", "Saved"); color: cAccent; font.family: "HKMC_FONT_R"; font.pixelSize: 18 }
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
                                    text: netRow.isCurrent ? tr("Disconnetti", "Disconnect") : (model.security === "OPEN" || netRow.isSaved ? tr("Connetti", "Connect") : tr("Connetti...", "Connect..."))
                                    color: netRow.isCurrent ? cDanger : (model.security === "WPA3-SAE" ? cWarn : cAccent)
                                    font.family: "HKMC_FONT_B"; font.pixelSize: 24
                                }
                                MouseArea {
                                    id: connMa; anchors.fill: parent
                                    onClicked: {
                                        playBeep();
                                        if (netRow.isCurrent) {
                                            runAction(
                                                tr("Disconnessione Wi-Fi...", "Disconnecting Wi-Fi..."),
                                                "/api/wifi/disconnect", "", null,
                                                tr("Wi-Fi disconnesso.", "Wi-Fi disconnected.")
                                            );
                                        } else if (model.security === "WPA3-SAE") {
                                            showToast(tr("WPA3-only non supportato da Gen5W. Su iPhone attiva 'Massima compatibilita' in Hotspot.", "WPA3-only is unsupported on Gen5W. On iPhone enable 'Maximize Compatibility' in Personal Hotspot."), true);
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
                        text: tr("Nessuna rete trovata. Tocca 'Cerca reti' per eseguire la scansione.", "No networks found. Tap 'Scan' to search nearby Wi-Fi.")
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
                                text: tr("Sicurezza: ", "Security: ") + model.security + (model.has_psk ? tr(" · Password salvata", " · Saved password") : tr(" · Rete aperta", " · Open network"))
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
                                Text { anchors.centerIn: parent; text: tr("Dimentica", "Forget"); color: cDanger; font.family: "HKMC_FONT_R"; font.pixelSize: 23 }
                                MouseArea {
                                    id: fgtMa; anchors.fill: parent
                                    onClicked: {
                                        playBeep();
                                        runAction(
                                            tr("Rimozione rete...", "Forgetting network..."),
                                            "/api/wifi/forget",
                                            "ssid=" + encodeURIComponent(model.ssid),
                                            function() { fetchSavedWifi(); },
                                            tr("Rete rimossa.", "Network forgotten.")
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
                                    text: savedRow.isCurrent ? tr("Connessa", "Connected") : tr("Connetti", "Connect")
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
                        text: tr("Nessuna rete salvata. Collegati a una rete Wi-Fi per salvarla.", "No saved networks yet. Connect to a Wi-Fi network to save it.")
                        color: cTextSub; font.family: "HKMC_FONT_R"; font.pixelSize: 26
                    }
                }
            }
        }

        // =====================================================================
        // TAB 3: SETTINGS (OOTB Hyundai Language Radio List + App Info)
        // =====================================================================
        Item {
            visible: appRoot.currentTab === 3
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
                        text: tr("Lingua / Language", "Language / Lingua")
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
                        height: 1; color: cDividerStrong
                    }

                    MouseArea {
                        id: langEnMa; anchors.fill: parent
                        onClicked: { playBeep(); setLanguage("en"); }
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
                            text: tr("Informazioni sistema", "System Information")
                            color: cTextStrong
                            font.family: "HKMC_FONT_B"
                            font.pixelSize: 28
                        }
                        Text {
                            text: "IONIQ Control v1.2  ·  " + (sysFwVersion ? sysFwVersion : "Gen5W_L") + "  ·  Host: " + sysHostname
                            color: cTextSub
                            font.family: "HKMC_FONT_R"
                            font.pixelSize: 23
                        }
                        Text {
                            text: tr("Tema attivo: ", "Active theme: ") + (isDay ? tr("Giorno (automatico)", "Day (automatic)") : tr("Notte (automatico)", "Night (automatic)")) + "  ·  Backend: " + (backendOnline ? "127.0.0.1:8787 OK" : "Offline")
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
                        text: tr("Preferenze dell'app", "App Preferences")
                        color: cTextStrong
                        font.family: "HKMC_FONT_B"
                        font.pixelSize: 30
                    }

                    Text {
                        width: parent.width
                        text: tr(
                            "Seleziona la lingua dell'interfaccia di IONIQ Control.\n\nLa scelta viene salvata in /rw_data/ioniqapp/settings.conf, si applica subito a tutte le schermate e alla tastiera touch, e viene mantenuta dopo il riavvio.",
                            "Select the display language for IONIQ Control.\n\nYour preference is saved in /rw_data/ioniqapp/settings.conf, applies immediately to all screens and the touch keyboard, and persists across reboots."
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
                    touchKb.title = tr("Password Wi-Fi (opzionale)", "Wi-Fi Password (optional)");
                    touchKb.subtitle = tr("Passo 2/2: rete '", "Step 2/2: network '") + pendingSsid + tr("' (vuoto per rete aperta)", "' (leave empty for open)");
                    touchKb.passwordMode = true;
                    touchKb.showPassword = false;
                    touchKb.allowEmpty = true;
                    touchKb.minLength = 8;
                    touchKb.maxLength = 63;
                    touchKb.allowHex64 = true;
                    touchKb.confirmLabel = tr("Connetti", "Connect");
                    touchKb.text = "";
                    touchKb.shifted = false;
                    touchKb.capsLock = false;
                    touchKb.symbolMode = false;
                } else if (kbFlow === "manual_psk") {
                    kbVisible = false;
                    connectToNetwork(pendingSsid, value, false);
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
                    text: tr("Riavviare il sistema?", "Reboot head unit?")
                    color: cTextStrong
                    font.family: "HKMC_FONT_B"; font.pixelSize: 34
                }
                Text {
                    width: parent.width
                    text: tr(
                        "L'unita eseguira un riavvio pulito. Di norma non e necessario per passare tra CarPlay Wireless, Wi-Fi e SSH.",
                        "The head unit will perform a clean reboot. Normally not required to switch between Wireless CarPlay, Wi-Fi and SSH."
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
                        Text { anchors.centerIn: parent; text: tr("Annulla", "Cancel"); color: cText; font.family: "HKMC_FONT_R"; font.pixelSize: 28 }
                        MouseArea {
                            id: rbNoMa; anchors.fill: parent
                            onClicked: { playBeep(); rebootModalVisible = false; }
                        }
                    }

                    Rectangle {
                        width: (parent.width - 18) / 2; height: 74; radius: 14
                        color: rbYesMa.pressed ? "#A62E2E" : cDanger
                        Text { anchors.centerIn: parent; text: tr("Riavvia ora", "Reboot now"); color: "#FFFFFF"; font.family: "HKMC_FONT_B"; font.pixelSize: 28 }
                        MouseArea {
                            id: rbYesMa; anchors.fill: parent
                            onClicked: {
                                playBeep();
                                rebootModalVisible = false;
                                runAction(tr("Riavvio in corso...", "Rebooting..."), "/api/system/reboot", "");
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
                    text: busyLabel || tr("Attendere...", "Please wait...")
                    color: cTextStrong
                    font.family: "HKMC_FONT_B"; font.pixelSize: 30
                }
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: tr("Operazione in corso sull'unita...", "Running on head unit...")
                    color: cAccent
                    font.family: "HKMC_FONT_R"; font.pixelSize: 23
                }
            }
        }
    }
}
