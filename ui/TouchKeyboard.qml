import QtQuick 2.3
import "I18n.js" as I18n
import "Vehicle.js" as Vehicle

/*
 * TouchKeyboard.qml - OOTB Hyundai Gen5W eco3.0 styled automotive touch keyboard (1920x720).
 * Auto-adapts to Day (light) and Night (dark) themes and uses Hyundai HKMC_FONT_R / HKMC_FONT_B.
 * Pure QtQuick 2.3 + ES5 JavaScript.
 */
Rectangle {
    id: kbRoot
    property bool isDay: true
    property string lang: "en"
    function t(text) { return I18n.translate(lang, text, []); }
    property bool smallScreen: false
    function fs(px) { return Vehicle.fontSize(px, smallScreen); }

    property string cBg:          isDay ? "#EAEEF1" : "#151B22"
    property string cBorder:      isDay ? "#C2CCD3" : "#2D3946"
    property string cKeyBg:       isDay ? "#F8FAFB" : "#222B35"
    property string cKeyBorder:   isDay ? "#C6CFD6" : "#364453"
    property string cKeyFuncBg:   isDay ? "#DFE5EA" : "#1B232C"
    property string cKeyPressed:  isDay ? "#CFEFF9" : "#16465C"
    property string cKeyPressBdr: "#00A8E8"
    property string cText:        isDay ? "#3E4A52" : "#E8EEF2"
    property string cTextSub:     isDay ? "#6E7C85" : "#8FA0AE"
    property string cAccent:      isDay ? "#00A4E4" : "#22B8EB"
    property string cInputBg:     isDay ? "#FFFFFF" : "#0F141A"

    color: cBg
    border.color: cBorder
    border.width: 2
    radius: 14

    property string text: ""
    property string title: "Wi-Fi Password"
    property string subtitle: ""
    property string placeholderText: ""
    property bool passwordMode: true
    property bool showPassword: false
    property string confirmLabel: "Connetti"
    property bool allowEmpty: false
    property int minLength: 0
    property int maxLength: 63
    property bool allowHex64: false

    property bool shifted: false
    property bool capsLock: false
    property bool symbolMode: false
    property bool revealLastChar: false
    property real lastShiftTapMs: 0

    Timer {
        id: revealTimer
        interval: 700
        repeat: false
        onTriggered: kbRoot.revealLastChar = false
    }
    signal accepted(string value)
    signal cancelled()
    signal keyBeep()

    property var rowsLower: [
        ["1","2","3","4","5","6","7","8","9","0","-","_"],
        ["q","w","e","r","t","y","u","i","o","p","@","#"],
        ["a","s","d","f","g","h","j","k","l",".","!","?"],
        ["z","x","c","v","b","n","m",",","/","*",":",";"]
    ]
    property var rowsUpper: [
        ["1","2","3","4","5","6","7","8","9","0","-","_"],
        ["Q","W","E","R","T","Y","U","I","O","P","@","#"],
        ["A","S","D","F","G","H","J","K","L",".","!","?"],
        ["Z","X","C","V","B","N","M",",","/","*",":",";"]
    ]
    property var rowsSymbols: [
        ["!","@","#","$","%","^","&","*","(",")","-","_"],
        ["+","=","[","]","{","}","\\","|",";",":","'","\""],
        ["<",">",",",".","?","/","~","`","1","2","3","4"],
        ["5","6","7","8","9","0","a","b","c","d","e","f"]
    ]

    function currentRows() {
        if (symbolMode) return rowsSymbols;
        return (shifted || capsLock) ? rowsUpper : rowsLower;
    }

    function effectiveMaxLen() {
        return allowHex64 ? 64 : maxLength;
    }

    function isValidInput() {
        if (text.length === 0) return allowEmpty;
        if (allowHex64 && text.length === 64) {
            return /^[0-9a-fA-F]{64}$/.test(text);
        }
        return text.length >= minLength && text.length <= maxLength;
    }

    function appendChar(ch) {
        keyBeep();
        if (text.length < effectiveMaxLen()) {
            text = text + ch;
            if (passwordMode && !showPassword) {
                revealLastChar = true;
                revealTimer.restart();
            }
            if (shifted && !capsLock && !symbolMode) {
                shifted = false;
            }
        }
    }

    function backspace() {
        keyBeep();
        revealLastChar = false;
        revealTimer.stop();
        if (text.length > 0) {
            text = text.substring(0, text.length - 1);
        }
    }

    function maskedText() {
        if (!passwordMode || showPassword) return text;
        if (text.length === 0) return "";
        var out = "";
        var maskCount = revealLastChar ? (text.length - 1) : text.length;
        for (var i = 0; i < maskCount; i++) out += "*";
        if (revealLastChar) out += text.charAt(text.length - 1);
        return out;
    }
    MouseArea {
        anchors.fill: parent
        onClicked: {}
    }

    Column {
        anchors.fill: parent
        anchors.margins: 18
        spacing: 12

        // Top input bar
        Row {
            width: parent.width
            height: 76
            spacing: 14

            Column {
                width: 390
                anchors.verticalCenter: parent.verticalCenter
                spacing: 0
                Text {
                    text: kbRoot.title
                    color: cText
                    font.family: "HKMC_FONT_B"
                    font.pixelSize: 28
                    height: 36; verticalAlignment: Text.AlignVCenter
                    elide: Text.ElideRight
                    width: parent.width
                }
                Text {
                    text: kbRoot.subtitle
                    color: cAccent
                    font.family: "HKMC_FONT_R"
                    font.pixelSize: fs(22)
                    height: 34; verticalAlignment: Text.AlignVCenter
                    fontSizeMode: Text.HorizontalFit
                    minimumPixelSize: 22
                    elide: Text.ElideRight
                    width: parent.width
                    visible: kbRoot.subtitle.length > 0
                }
            }

            // Input preview box
            Rectangle {
                width: parent.width - 390 - (passwordMode ? 330 : 170) - 28
                height: 68
                anchors.verticalCenter: parent.verticalCenter
                radius: 10
                color: cInputBg
                border.color: cAccent
                border.width: 2

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.left: parent.left
                    anchors.right: lenBadge.left
                    anchors.leftMargin: 18
                    anchors.rightMargin: 10
                    textFormat: Text.PlainText
                    text: kbRoot.text.length > 0 ? kbRoot.maskedText() : (kbRoot.placeholderText.length > 0 ? kbRoot.placeholderText : (kbRoot.passwordMode ? t("Enter password...") : t("Enter network name (SSID)...")))
                    color: kbRoot.text.length > 0 ? cText : cTextSub
                    font.family: "HKMC_FONT_R"
                    font.pixelSize: 30
                    elide: Text.ElideLeft
                }
                Text {
                    id: lenBadge
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.right: parent.right
                    anchors.rightMargin: 14
                    text: (kbRoot.minLength > 0 && kbRoot.text.length > 0 && kbRoot.text.length < kbRoot.minLength)
                          ? (kbRoot.text.length + "/" + kbRoot.minLength + "+")
                          : (kbRoot.text.length + "/" + kbRoot.maxLength)
                    color: (kbRoot.text.length > 0 && !kbRoot.isValidInput()) ? "#D97706" : cTextSub
                    font.family: "HKMC_FONT_R"
                    font.pixelSize: fs(20)
                }
            }

            // Show / Hide password
            Rectangle {
                visible: kbRoot.passwordMode
                width: 146
                height: 68
                anchors.verticalCenter: parent.verticalCenter
                radius: 10
                color: showMouse.pressed ? cKeyPressed : (kbRoot.showPassword ? cKeyPressed : cKeyFuncBg)
                border.color: kbRoot.showPassword ? cAccent : cKeyBorder
                border.width: kbRoot.showPassword ? 2 : 1
                Text {
                    anchors.centerIn: parent
                    text: kbRoot.showPassword ? t("Hide") : t("Show")
                    color: kbRoot.showPassword ? cAccent : cText
                    font.family: "HKMC_FONT_R"
                    font.pixelSize: fs(24)
                    width: parent.width - 16
                    height: parent.height
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                    fontSizeMode: Text.HorizontalFit
                    minimumPixelSize: 21
                }
                MouseArea {
                    id: showMouse
                    anchors.fill: parent
                    onClicked: { keyBeep(); kbRoot.showPassword = !kbRoot.showPassword; }
                }
            }

            // Clear button
            Rectangle {
                width: 146
                height: 68
                anchors.verticalCenter: parent.verticalCenter
                radius: 10
                color: clrMouse.pressed ? cKeyPressed : cKeyFuncBg
                border.color: clrMouse.pressed ? cAccent : cKeyBorder
                border.width: 1
                Text {
                    anchors.centerIn: parent
                    text: t("Clear")
                    color: cText
                    font.family: "HKMC_FONT_R"
                    font.pixelSize: fs(24)
                    width: parent.width - 16
                    height: parent.height
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                    fontSizeMode: Text.HorizontalFit
                    minimumPixelSize: 21
                }
                MouseArea {
                    id: clrMouse
                    anchors.fill: parent
                    onClicked: { keyBeep(); kbRoot.text = ""; }
                }
            }
        }

        // 4 character rows (12 keys per row)
        Repeater {
            model: 4
            delegate: Row {
                id: keyRow
                property int rowIdx: index
                width: parent.width
                height: 76
                spacing: 8

                Repeater {
                    model: 12
                    delegate: Rectangle {
                        property string keyChar: kbRoot.currentRows()[keyRow.rowIdx][index]
                        width: Math.floor((keyRow.width - 11 * 8) / 12)
                        height: 74
                        radius: 10
                        color: keyMa.pressed ? cKeyPressed : cKeyBg
                        border.color: keyMa.pressed ? cKeyPressBdr : cKeyBorder
                        border.width: keyMa.pressed ? 2 : 1

                        Text {
                            anchors.centerIn: parent
                            text: keyChar
                            color: keyMa.pressed ? cAccent : cText
                            font.family: "HKMC_FONT_R"
                            font.pixelSize: 33
                        }
                        MouseArea {
                            id: keyMa
                            anchors.fill: parent
                            onClicked: kbRoot.appendChar(keyChar)
                        }
                    }
                }
            }
        }

        // Bottom control row
        Row {
            width: parent.width
            height: 78
            spacing: 10

            // Shift
            Rectangle {
                width: 185
                height: 76
                radius: 10
                color: shiftMa.pressed ? cKeyPressed : ((kbRoot.shifted || kbRoot.capsLock) && !kbRoot.symbolMode ? cKeyPressed : cKeyFuncBg)
                border.color: (kbRoot.shifted || kbRoot.capsLock) && !kbRoot.symbolMode ? cAccent : cKeyBorder
                border.width: (kbRoot.shifted || kbRoot.capsLock) && !kbRoot.symbolMode ? 2 : 1
                Text {
                    anchors.centerIn: parent
                    text: kbRoot.capsLock ? "CAPS ON" : (kbRoot.shifted ? t("Shift 1x") : t("Shift"))
                    color: (kbRoot.shifted || kbRoot.capsLock) && !kbRoot.symbolMode ? cAccent : cText
                    font.family: kbRoot.capsLock ? "HKMC_FONT_B" : "HKMC_FONT_R"
                    font.pixelSize: fs(25)
                    width: parent.width - 16
                    height: parent.height
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                    fontSizeMode: Text.HorizontalFit
                    minimumPixelSize: 22
                }
                MouseArea {
                    id: shiftMa
                    anchors.fill: parent
                    onClicked: {
                        keyBeep();
                        kbRoot.symbolMode = false;
                        var now = Date.now();
                        if (kbRoot.capsLock) {
                            kbRoot.capsLock = false;
                            kbRoot.shifted = false;
                        } else if (kbRoot.shifted && (now - kbRoot.lastShiftTapMs) < 450) {
                            kbRoot.capsLock = true;
                            kbRoot.shifted = true;
                        } else {
                            kbRoot.shifted = !kbRoot.shifted;
                        }
                        kbRoot.lastShiftTapMs = now;
                    }
                }
            }

            // Symbols
            Rectangle {
                width: 175
                height: 76
                radius: 10
                color: symMa.pressed ? cKeyPressed : (kbRoot.symbolMode ? cKeyPressed : cKeyFuncBg)
                border.color: kbRoot.symbolMode ? cAccent : cKeyBorder
                border.width: kbRoot.symbolMode ? 2 : 1
                Text {
                    anchors.centerIn: parent
                    text: kbRoot.symbolMode ? "ABC" : "!@# 123"
                    color: kbRoot.symbolMode ? cAccent : cText
                    font.family: "HKMC_FONT_R"
                    font.pixelSize: fs(25)
                    width: parent.width - 16
                    height: parent.height
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                    fontSizeMode: Text.HorizontalFit
                    minimumPixelSize: 22
                }
                MouseArea {
                    id: symMa
                    anchors.fill: parent
                    onClicked: { keyBeep(); kbRoot.symbolMode = !kbRoot.symbolMode; }
                }
            }

            // Space
            Rectangle {
                width: parent.width - 185 - 175 - 210 - 210 - 250 - 50
                height: 76
                radius: 10
                color: spcMa.pressed ? cKeyPressed : cKeyBg
                border.color: spcMa.pressed ? cAccent : cKeyBorder
                border.width: 1
                Text {
                    anchors.centerIn: parent
                    text: t("Space")
                    color: cTextSub
                    font.family: "HKMC_FONT_R"
                    font.pixelSize: fs(25)
                    width: parent.width - 16
                    height: parent.height
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                    fontSizeMode: Text.HorizontalFit
                    minimumPixelSize: 22
                }
                MouseArea {
                    id: spcMa
                    anchors.fill: parent
                    onClicked: kbRoot.appendChar(" ")
                }
            }

            // Backspace
            Rectangle {
                width: 210
                height: 76
                radius: 10
                color: bsMa.pressed ? cKeyPressed : cKeyFuncBg
                border.color: bsMa.pressed ? cAccent : cKeyBorder
                border.width: 1
                Text {
                    anchors.centerIn: parent
                    text: t("Delete|keyboard")
                    color: cText
                    font.family: "HKMC_FONT_R"
                    font.pixelSize: fs(25)
                    width: parent.width - 16
                    height: parent.height
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                    fontSizeMode: Text.HorizontalFit
                    minimumPixelSize: 22
                }
                MouseArea {
                    id: bsMa
                    anchors.fill: parent
                    onClicked: kbRoot.backspace()
                    onPressAndHold: { keyBeep(); kbRoot.text = ""; }
                }
            }

            // Cancel
            Rectangle {
                width: 210
                height: 76
                radius: 10
                color: canMa.pressed ? cKeyPressed : cKeyFuncBg
                border.color: canMa.pressed ? cAccent : cKeyBorder
                border.width: 1
                Text {
                    anchors.centerIn: parent
                    text: t("Cancel")
                    color: cText
                    font.family: "HKMC_FONT_R"
                    font.pixelSize: fs(25)
                    width: parent.width - 16
                    height: parent.height
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                    fontSizeMode: Text.HorizontalFit
                    minimumPixelSize: 22
                }
                MouseArea {
                    id: canMa
                    anchors.fill: parent
                    onClicked: { keyBeep(); kbRoot.cancelled(); }
                }
            }

            // Confirm
            Rectangle {
                width: 250
                height: 76
                radius: 10
                property bool canOk: kbRoot.isValidInput()
                color: !canOk ? cKeyFuncBg : (okMa.pressed ? "#0089C2" : cAccent)
                border.color: canOk ? cAccent : cKeyBorder
                border.width: 1
                Text {
                    anchors.centerIn: parent
                    text: kbRoot.confirmLabel
                    color: parent.canOk ? "#FFFFFF" : cTextSub
                    font.family: "HKMC_FONT_B"
                    font.pixelSize: fs(27)
                    width: parent.width - 16
                    height: parent.height
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                    fontSizeMode: Text.HorizontalFit
                    minimumPixelSize: 24
                }
                MouseArea {
                    id: okMa
                    anchors.fill: parent
                    enabled: parent.canOk
                    onClicked: { keyBeep(); kbRoot.accepted(kbRoot.text); }
                }
            }
        }
    }
}
