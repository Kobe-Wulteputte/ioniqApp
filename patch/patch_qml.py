#!/usr/bin/env python3
"""Anchor-verified patcher for Gen5W_L QML files:
  AppHomeScreen (qml_eco3.0):
    - component/QMenuPageNoDrag.qml
    - HomeScreen/QHMI_HomeScreenMain_Advanced.qml
  AppStandbyClock (qml_eco3.0, optional when standby_qml_dir is provided):
    - Screen_AppStandbyClock_Confirm_Profile.qml
    - Screen_AppStandbyClock_Confirm.qml

Never modifies firmware files in-place; writes patched copies to <out_dir>.
Fails closed if any anchor does not match the exact expected occurrence count.
"""
import hashlib
import os
import sys


def sha256_file(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        while True:
            chunk = f.read(65536)
            if not chunk:
                break
            h.update(chunk)
    return h.hexdigest()


def replace_exact(src, old, new, expected_count, label):
    cnt = src.count(old)
    if cnt != expected_count:
        raise RuntimeError(
            f"Anchor mismatch for {label}: expected {expected_count} occurrence(s), found {cnt}"
        )
    return src.replace(old, new)


def patch_menu_page(src, ui_base="file:///rw_data/ioniqapp/ui"):
    src = replace_exact(
        src,
        "    property var pageModel\n",
        (
            "    property var pageModel\n"
            "    property bool enableIoniqControlTile: false\n"
            "    property int ioniqControlSlot: -1\n"
            "    property int ioniqTermSlot: -1\n"
            "    function recomputeIoniqSlots() {\n"
            "        ioniqControlSlot = -1;\n"
            "        ioniqTermSlot = -1;\n"
            "        if (!enableIoniqControlTile || !pageModel) return;\n"
            "        var cnt = 0;\n"
            "        if (typeof pageModel.count === \"number\") cnt = pageModel.count;\n"
            "        else if (typeof pageModel.length === \"number\") cnt = pageModel.length;\n"
            "        for (var i = 0; i < cnt; i++) {\n"
            "            var it = (typeof pageModel.get === \"function\") ? pageModel.get(i) : pageModel[i];\n"
            "            var vis = (it && it.visible === true);\n"
            "            if (!vis) {\n"
            "                if (ioniqControlSlot === -1) ioniqControlSlot = i;\n"
            "                else if (ioniqTermSlot === -1) { ioniqTermSlot = i; break; }\n"
            "            }\n"
            "        }\n"
            "    }\n"
            "    onPageModelChanged: recomputeIoniqSlots()\n"
            "    onEnableIoniqControlTileChanged: recomputeIoniqSlots()\n"
        ),
        1,
        "QMenuPageNoDrag.pageModel",
    )

    custom_tile_qml = f"""        property bool isCustomTile: root.enableIoniqControlTile && !(model.visible === true) && (root.ioniqControlSlot === index)
        property bool isTermTile: root.enableIoniqControlTile && !(model.visible === true) && (root.ioniqTermSlot === index)
        Component.onCompleted: {{
            if (root.enableIoniqControlTile && !(model.visible === true)) {{
                if (root.ioniqControlSlot === -1 || index < root.ioniqControlSlot) {{
                    if (root.ioniqControlSlot !== -1 && (root.ioniqTermSlot === -1 || root.ioniqControlSlot < root.ioniqTermSlot)) {{
                        root.ioniqTermSlot = root.ioniqControlSlot;
                    }}
                    root.ioniqControlSlot = index;
                }} else if (index !== root.ioniqControlSlot && (root.ioniqTermSlot === -1 || index < root.ioniqTermSlot)) {{
                    root.ioniqTermSlot = index;
                }}
            }}
        }}

        Item {{
            id: ioniqControlTile
            anchors.fill: parent
            visible: itemContent.isCustomTile || itemContent.isTermTile
            z: 20

            Q_ThemeImage {{
                anchors.centerIn: parent
                visible: typeof defineModel !== "undefined" && !!defineModel.home_bg_icon_n
                themeSource: (typeof defineModel !== "undefined" && defineModel.home_bg_icon_n) ? defineModel.home_bg_icon_n : ""
            }}

            Q_ThemeImage {{
                anchors.fill: parent
                themeSource: root.imageP
                fillMode: Image.TileHorizontally
                visible: customTileMa.pressed && customTileMa.containsMouse
            }}

            Image {{
                id: customTileIcon
                anchors.top: parent.top
                anchors.topMargin: 51
                anchors.horizontalCenter: parent.horizontalCenter
                width: 99
                height: 99
                smooth: true
                source: itemContent.isTermTile ? "{ui_base}/icon_ioniq_terminal.png" : "{ui_base}/icon_ioniq_control.png"
            }}

            QText {{
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.verticalCenter: customTileIcon.bottom
                anchors.verticalCenterOffset: 38
                width: parent.width - 10
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignVCenter
                color: HomeThemeHelper.normalTextColor
                font.pixelSize: 39
                lineHeightMode: Text.FixedHeight
                lineHeight: 39
                text: itemContent.isTermTile ? "Terminal" : "IONIQ Control"
            }}

            MouseArea {{
                id: customTileMa
                anchors.fill: parent
                enabled: itemContent.isCustomTile || itemContent.isTermTile
                onClicked: {{
                    QML_Handler.qmlSendEvtKey(HMIEVENTS.EVT_HOME_SOUND_BEEP_PLAY)
                    root.itemClicked(itemContent.isTermTile ? 99002 : 99001, false)
                }}
            }}
        }}
"""

    src = replace_exact(
        src,
        "        property bool atPressState: true\n",
        "        property bool atPressState: true\n" + custom_tile_qml,
        1,
        "QMenuPageNoDrag.delegate",
    )
    return src


def patch_home_main(src, ui_base="file:///rw_data/ioniqapp/ui"):
    src = replace_exact(
        src,
        "QRootScreen {\n",
        (
            "QRootScreen {\n"
            "    property bool ioniqControlOpen: false\n"
            "    property bool ioniqTerminalOpen: false\n"
            "    property int ioniqStarLastCount: -1\n"
            "    function ioniqCountEmptySlots(p) {\n"
            "        var m = getPageDisplayListModel(p);\n"
            "        if (!m) return 0;\n"
            "        var cnt = 0;\n"
            "        if (typeof m.count === \"number\") cnt = m.count;\n"
            "        else if (typeof m.length === \"number\") cnt = m.length;\n"
            "        var empty = 0;\n"
            "        for (var i = 0; i < cnt; i++) {\n"
            "            var it = (typeof m.get === \"function\") ? m.get(i) : m[i];\n"
            "            if (!(it && it.visible === true)) empty += 1;\n"
            "        }\n"
            "        return empty;\n"
            "    }\n"
        ),
        1,
        "QHMI_HomeScreenMain_Advanced.QRootScreen",
    )

    src = replace_exact(
        src,
        "                    pageIndex: allMenuIndex\n",
        (
            "                    pageIndex: allMenuIndex\n"
            "                    enableIoniqControlTile: (allMenuIndex === totalPagesNormalMode - 1)\n"
        ),
        3,
        "QHMI_HomeScreenMain_Advanced.pageIndex",
    )

    src = replace_exact(
        src,
        "                    onItemClicked: {\n"
        "                        QML_Handler.qmlSendEvtKey(HMIEVENTS.EVT_MAIN_LIST_ITEMCLICKED, _itemID)\n"
        "                    }\n",
        (
            "                    onItemClicked: {\n"
            "                        if (_itemID === 99001) {\n"
            "                            ioniqTerminalOpen = false\n"
            "                            ioniqControlOpen = true\n"
            "                        } else if (_itemID === 99002) {\n"
            "                            ioniqControlOpen = false\n"
            "                            ioniqTerminalOpen = true\n"
            "                        } else {\n"
            "                            QML_Handler.qmlSendEvtKey(HMIEVENTS.EVT_MAIN_LIST_ITEMCLICKED, _itemID)\n"
            "                        }\n"
            "                    }\n"
        ),
        3,
        "QHMI_HomeScreenMain_Advanced.onItemClicked",
    )

    src = replace_exact(
        src,
        "        // Checking condition to prevent reload list.\n",
        (
            "        if (index >= 1 && index < 3 && ioniqCountEmptySlots(index - 1) < 2 && ioniqCountEmptySlots(index) >= 2)\n"
            "        {\n"
            "            index = index + 1\n"
            "        }\n"
            "        // Checking condition to prevent reload list.\n"
        ),
        1,
        "QHMI_HomeScreenMain_Advanced.updateDisplayList",
    )

    src = replace_exact(
        src,
        "        onRequestUpdatePageIndexChanged: {\n",
        "        onRequestUpdatePageIndexChanged: {\n            ioniqControlOpen = false\n            ioniqTerminalOpen = false\n",
        1,
        "QHMI_HomeScreenMain_Advanced.onRequestUpdatePageIndexChanged",
    )

    idx = src.rfind("}")
    if idx == -1:
        raise RuntimeError("No closing brace in QHMI_HomeScreenMain_Advanced.qml")

    loader_block = f"""
    Loader {{
        id: ioniqControlLoader
        anchors.fill: parent
        z: 9999
        active: ioniqControlOpen
        visible: ioniqControlOpen
        source: ioniqControlOpen ? "{ui_base}/IoniqControlApp.qml" : ""
    }}

    Connections {{
        target: ioniqControlLoader.item
        ignoreUnknownSignals: true
        onCloseRequested: ioniqControlOpen = false
    }}

    Loader {{
        id: ioniqTerminalLoader
        anchors.fill: parent
        z: 9999
        active: ioniqTerminalOpen
        visible: ioniqTerminalOpen
        source: ioniqTerminalOpen ? "{ui_base}/IoniqTerminalApp.qml" : ""
    }}

    Connections {{
        target: ioniqTerminalLoader.item
        ignoreUnknownSignals: true
        onCloseRequested: ioniqTerminalOpen = false
    }}

    function ioniqCheckStarKey() {{
        var xhr = new XMLHttpRequest()
        xhr.open("GET", "http://127.0.0.1:8787/api/starkey/poll", true)
        xhr.onreadystatechange = function() {{
            if (xhr.readyState !== XMLHttpRequest.DONE || xhr.status !== 200) return
            try {{
                var d = JSON.parse(xhr.responseText)
                if (!d || !d.ok) return
                var cnt = parseInt(d.count, 10)
                var ts = parseInt(d.ts, 10)
                if (isNaN(cnt)) return
                var nowS = Math.floor(Date.now() / 1000)
                if (ioniqStarLastCount === -1) {{
                    ioniqStarLastCount = cnt
                    if (cnt > 0 && ts > 0 && Math.abs(nowS - ts) <= 4) {{
                        ioniqTerminalOpen = false
                        ioniqControlOpen = true
                    }}
                }} else if (cnt !== ioniqStarLastCount) {{
                    ioniqStarLastCount = cnt
                    if (cnt > 0) {{
                        ioniqTerminalOpen = false
                        ioniqControlOpen = true
                    }}
                }}
            }} catch (e) {{}}
        }}
        try {{ xhr.send(null) }} catch (e) {{}}
    }}

    Timer {{
        id: ioniqStarTimer
        interval: 650
        repeat: true
        triggeredOnStart: true
        running: !ioniqControlOpen && !ioniqTerminalOpen && !(typeof AppHomeModel !== "undefined" && AppHomeModel.isAtOtherApp)
        onTriggered: ioniqCheckStarKey()
    }}
}}
"""
    src = src[:idx] + loader_block
    return src


def patch_confirm_profile(src):
    # 1. Add auto-confirm state properties on QRootScreen
    src = replace_exact(
        src,
        "    property bool isPressedConfirm: false\n",
        (
            "    property bool isPressedConfirm: false\n"
            "    property bool ioniqAutoConfirmSent: false\n"
            "    property bool ioniqShowFallbackUi: false\n"
            "    property bool ioniqArmed: true\n"
        ),
        1,
        "Confirm_Profile.isPressedConfirm",
    )

    # 2. Suppress brief visual flash of disclaimer/profile cards while auto-confirm runs
    #    (fallback timer guarantees visibility after 4s if anything blocks auto-confirm)
    bg_anchor = "    QThemeImage {\n        id: bg\n"
    if src.count(bg_anchor) != 1:
        bg_anchor = "    Image {\n        id: bg\n"
    src = replace_exact(
        src,
        bg_anchor,
        bg_anchor + "        opacity: root.ioniqShowFallbackUi ? 1.0 : 0.0\n",
        1,
        "Confirm_Profile.bg",
    )
    src = replace_exact(
        src,
        "    QItem{\n        id: txtArea\n",
        "    QItem{\n        id: txtArea\n        opacity: root.ioniqShowFallbackUi ? 1.0 : 0.0\n",
        1,
        "Confirm_Profile.txtArea",
    )
    src = replace_exact(
        src,
        "    QItem{\n        id: userProfileArea\n",
        "    QItem{\n        id: userProfileArea\n        opacity: root.ioniqShowFallbackUi ? 1.0 : 0.0\n",
        1,
        "Confirm_Profile.userProfileArea",
    )

    # 3. Inject guarded auto-confirm logic + 4s fail-safe reveal right before closing brace
    idx = src.rfind("}")
    if idx == -1:
        raise RuntimeError("No closing brace in Screen_AppStandbyClock_Confirm_Profile.qml")

    auto_block = """
    function ioniqDisarmAndReveal(reason) {
        ioniqShowFallbackUi = true;
        ioniqAutoConfirmSent = true;
        ioniqArmed = false;
        ioniqAutoConfirmPoll.stop();
        ioniqAutoConfirmFallback.stop();
        if (reason) console.log("[3] [IONIQAPP] auto-confirm disarmed: " + reason);
    }

    function ioniqCheckManualGuards() {
        if (AppStandbyClockModel.isCalling) {
            ioniqDisarmAndReveal("isCalling");
            return true;
        }
        if (AppStandbyClockModel.isSysPopupOn || AppStandbyClockModel.currentPopupID !== 0) {
            ioniqDisarmAndReveal("popup");
            return true;
        }
        var mp = AppStandbyClockModel.modelProfile;
        if (mp && mp.crtDriver !== -1 && mp.firstDriverID !== -1 && mp.crtDriver !== mp.firstDriverID) {
            ioniqDisarmAndReveal("manualProfileSwitch");
            return true;
        }
        return false;
    }

    function ioniqTryAutoConfirm(isRetry) {
        if (!ioniqArmed) {
            ioniqShowFallbackUi = true;
            return;
        }
        if (ioniqCheckManualGuards()) return;
        if (!AppStandbyClockModel.enableBtn) return;
        if (ioniqAutoConfirmSent && !isRetry) return;
        ioniqAutoConfirmSent = true;
        isPressedConfirm = true;
        var mp = AppStandbyClockModel.modelProfile;
        console.log("[3] [IONIQAPP] auto-confirm profile disclaimer (retry=" + (isRetry ? 1 : 0)
                    + ", crt=" + (mp ? mp.crtDriver : "null")
                    + ", first=" + (mp ? mp.firstDriverID : "null") + ")");
        QML_Handler.qmlSendEvtKey(HMIEVENTS.KEY_EVT_CONFIRMSCREEN_BUTTON_CONFIRM_CLICKED);
    }

    Timer {
        id: ioniqAutoConfirmPoll
        interval: 150
        repeat: true
        running: true
        property int ticks: 0
        onTriggered: {
            ticks += 1;
            if (!ioniqArmed) {
                stop();
                ioniqAutoConfirmFallback.stop();
                ioniqShowFallbackUi = true;
                return;
            }
            if (AppStandbyClockModel.appIDFromAppMainFront !== 10 &&
                AppStandbyClockModel.appIDFromAppMainFront !== 0) {
                stop();
                ioniqAutoConfirmFallback.stop();
                ioniqShowFallbackUi = true;
                isPressedConfirm = false;
                ioniqArmed = false;
                return;
            }
            // Check manual Change User / call / popup immediately on tick 1 (0ms reveal, no 750ms blank!)
            if (ioniqCheckManualGuards()) return;
            // Wait ~750ms (ticks >= 5) so inter_show_window_fg finishes DRAW FINISHED cleanly
            if (ticks >= 5 && !ioniqAutoConfirmSent && AppStandbyClockModel.enableBtn) {
                ioniqTryAutoConfirm(false);
            } else if (ioniqAutoConfirmSent && (ticks === 10 || ticks === 16 || ticks === 22 || ticks === 30)) {
                ioniqTryAutoConfirm(true);
            }
            if (ticks >= 34) {
                stop();
                ioniqShowFallbackUi = true;
            }
        }
    }

    Timer {
        id: ioniqAutoConfirmFallback
        interval: 5500
        repeat: false
        running: true
        onTriggered: {
            if (!ioniqShowFallbackUi) {
                console.log("[3] [IONIQAPP] auto-confirm 5.5s fallback reveal");
                ioniqShowFallbackUi = true;
            }
        }
    }

    Connections {
        target: AppStandbyClockModel
        onEnableBtnChanged: {
            if (ioniqArmed && AppStandbyClockModel.enableBtn && !ioniqAutoConfirmSent && ioniqAutoConfirmPoll.ticks >= 5) {
                ioniqTryAutoConfirm(false);
            }
        }
        onConfirmIsStartChanged: {
            // Confirm accepted by C++ engine (loading/PIN/transition started): stop retry spam!
            ioniqAutoConfirmPoll.stop();
        }
        onAccStatusChanged: {
            if (!AppStandbyClockModel.accStatus) {
                ioniqArmed = true;
            }
        }
        onIsPowerOffChanged: {
            if (AppStandbyClockModel.isPowerOff) {
                ioniqArmed = true;
            }
        }
        onAppIDFromAppMainFrontChanged: {
            if (AppStandbyClockModel.appIDFromAppMainFront !== 10 &&
                AppStandbyClockModel.appIDFromAppMainFront !== 0) {
                // Left foreground cleanly: restore visible default & disarm until next ACC/Power OFF
                ioniqAutoConfirmPoll.stop();
                ioniqAutoConfirmFallback.stop();
                ioniqShowFallbackUi = true;
                isPressedConfirm = false;
                ioniqArmed = false;
            } else if (AppStandbyClockModel.appIDFromAppMainFront === 10) {
                if (ioniqArmed) {
                    // Genuine warm ACC/Power wake: re-run auto-confirm cleanly
                    ioniqAutoConfirmSent = false;
                    ioniqShowFallbackUi = false;
                    isPressedConfirm = false;
                    ioniqAutoConfirmPoll.ticks = 0;
                    ioniqAutoConfirmPoll.restart();
                    ioniqAutoConfirmFallback.restart();
                } else {
                    // Manual Change User while powered on: reveal immediately, zero auto-dismiss
                    ioniqShowFallbackUi = true;
                    ioniqAutoConfirmSent = true;
                }
            }
        }
    }
}
"""
    return src[:idx] + auto_block


def patch_confirm_simple(src):
    src = replace_exact(
        src,
        "    property bool isWideScreen: AppStandbyClockModel.wideScreen\n",
        (
            "    property bool isWideScreen: AppStandbyClockModel.wideScreen\n"
            "    property bool ioniqAutoConfirmSent: false\n"
            "    property bool ioniqShowFallbackUi: false\n"
            "    property bool ioniqArmed: true\n"
        ),
        1,
        "Confirm_Simple.isWideScreen",
    )

    src = replace_exact(
        src,
        "    Item {\n        id: bg\n",
        "    Item {\n        id: bg\n        opacity: root.ioniqShowFallbackUi ? 1.0 : 0.0\n",
        1,
        "Confirm_Simple.bg",
    )
    src = replace_exact(
        src,
        "    Item {\n        id: group1\n",
        "    Item {\n        id: group1\n        opacity: root.ioniqShowFallbackUi ? 1.0 : 0.0\n",
        1,
        "Confirm_Simple.group1",
    )
    src = replace_exact(
        src,
        "    Item {\n        id:     group2\n",
        "    Item {\n        id:     group2\n        opacity: root.ioniqShowFallbackUi ? 1.0 : 0.0\n",
        1,
        "Confirm_Simple.group2",
    )

    idx = src.rfind("}")
    if idx == -1:
        raise RuntimeError("No closing brace in Screen_AppStandbyClock_Confirm.qml")

    auto_block = """
    function ioniqTryAutoConfirm(isRetry) {
        if (!ioniqArmed) {
            ioniqShowFallbackUi = true;
            return;
        }
        if (AppStandbyClockModel.isCalling || AppStandbyClockModel.isSysPopupOn || AppStandbyClockModel.currentPopupID !== 0) {
            ioniqShowFallbackUi = true;
            ioniqAutoConfirmSent = true;
            ioniqArmed = false;
            ioniqAutoConfirmPoll.stop();
            ioniqAutoConfirmFallback.stop();
            return;
        }
        if (!AppStandbyClockModel.enableBtn) return;
        if (ioniqAutoConfirmSent && !isRetry) return;
        ioniqAutoConfirmSent = true;
        console.log("[3] [IONIQAPP] auto-confirm simple disclaimer (retry=" + (isRetry ? 1 : 0) + ")");
        QML_Handler.qmlSendEvtKey(HMIEVENTS.KEY_EVT_CONFIRMSCREEN_BUTTON_CONFIRM_CLICKED);
    }

    Timer {
        id: ioniqAutoConfirmPoll
        interval: 150
        repeat: true
        running: true
        property int ticks: 0
        onTriggered: {
            ticks += 1;
            if (!ioniqArmed) {
                stop();
                ioniqAutoConfirmFallback.stop();
                ioniqShowFallbackUi = true;
                return;
            }
            if (AppStandbyClockModel.appIDFromAppMainFront !== 10 &&
                AppStandbyClockModel.appIDFromAppMainFront !== 0) {
                stop();
                ioniqAutoConfirmFallback.stop();
                ioniqShowFallbackUi = true;
                ioniqArmed = false;
                return;
            }
            if (AppStandbyClockModel.isCalling || AppStandbyClockModel.isSysPopupOn || AppStandbyClockModel.currentPopupID !== 0) {
                stop();
                ioniqAutoConfirmFallback.stop();
                ioniqShowFallbackUi = true;
                ioniqAutoConfirmSent = true;
                ioniqArmed = false;
                return;
            }
            if (ticks >= 5 && !ioniqAutoConfirmSent && AppStandbyClockModel.enableBtn) {
                ioniqTryAutoConfirm(false);
            } else if (ioniqAutoConfirmSent && (ticks === 10 || ticks === 16 || ticks === 22 || ticks === 30)) {
                ioniqTryAutoConfirm(true);
            }
            if (ticks >= 34) {
                stop();
                ioniqShowFallbackUi = true;
            }
        }
    }

    Timer {
        id: ioniqAutoConfirmFallback
        interval: 5500
        repeat: false
        running: true
        onTriggered: {
            if (!ioniqShowFallbackUi) {
                ioniqShowFallbackUi = true;
            }
        }
    }

    Connections {
        target: AppStandbyClockModel
        onEnableBtnChanged: {
            if (ioniqArmed && AppStandbyClockModel.enableBtn && !ioniqAutoConfirmSent && ioniqAutoConfirmPoll.ticks >= 5) {
                ioniqTryAutoConfirm(false);
            }
        }
        onConfirmIsStartChanged: {
            ioniqAutoConfirmPoll.stop();
        }
        onAccStatusChanged: {
            if (!AppStandbyClockModel.accStatus) ioniqArmed = true;
        }
        onIsPowerOffChanged: {
            if (AppStandbyClockModel.isPowerOff) ioniqArmed = true;
        }
        onAppIDFromAppMainFrontChanged: {
            if (AppStandbyClockModel.appIDFromAppMainFront !== 10 &&
                AppStandbyClockModel.appIDFromAppMainFront !== 0) {
                ioniqAutoConfirmPoll.stop();
                ioniqAutoConfirmFallback.stop();
                ioniqShowFallbackUi = true;
                ioniqArmed = false;
            } else if (AppStandbyClockModel.appIDFromAppMainFront === 10) {
                if (ioniqArmed) {
                    ioniqAutoConfirmSent = false;
                    ioniqShowFallbackUi = false;
                    ioniqAutoConfirmPoll.ticks = 0;
                    ioniqAutoConfirmPoll.restart();
                    ioniqAutoConfirmFallback.restart();
                } else {
                    ioniqShowFallbackUi = true;
                    ioniqAutoConfirmSent = true;
                }
            }
        }
    }
}
"""
    return src[:idx] + auto_block


def patch_statusbar(src, ui_base="file:///rw_data/ioniqapp/ui"):
    """Inject native Day/Night ColorOverlay quick-action buttons into Statusbar/qml_eco3.0/main.qml:
      - Battery Pre-conditioning toggle (right of date)
      - Apple CarPlay quick-switch (left of clock, or beside battery when voice button is shown)
    """
    for anchor in (
        "id: rightList",
        "id:                     date",
        "id: voiceBTN",
        "leftMargin:         ST_DEVICE_WIDTH !== 1920 ? 788 : 1116",
    ):
        if src.count(anchor) != 1:
            raise RuntimeError(f"Statusbar anchor mismatch: {anchor!r} found {src.count(anchor)}x")

    idx = src.rstrip().rfind("}")
    if idx == -1:
        raise RuntimeError("No closing brace in Statusbar/qml_eco3.0/main.qml")

    is_eco3 = "TextColorEco3DayNormal" in src
    is_new2 = (not is_eco3) and ("TextColorNewDayNormal" in src)

    def bar_btn(name, x_expr, img_name, path, body):
        if is_eco3:
            color_expr = (
                f"iqBar{name}Area.pressed\n"
                f"                   ? (AppStatusbarModel.dayNightMode ? SttBar_ConstantModel.TextColorEco3DayPress : SttBar_ConstantModel.TextColorEco3NightPress)\n"
                f"                   : (AppStatusbarModel.dayNightMode ? SttBar_ConstantModel.TextColorEco3DayNormal : SttBar_ConstantModel.TextColorEco3NightNormal)"
            )
        elif is_new2:
            color_expr = (
                f"AppStatusbarModel.getBuyer === 0\n"
                f"                   ? (iqBar{name}Area.pressed ? SttBar_ConstantModel.TextColorNewGui4ThPress : SttBar_ConstantModel.TextColorNewNightNormal)\n"
                f"                   : (AppStatusbarModel.dayNightMode ? (iqBar{name}Area.pressed ? SttBar_ConstantModel.TextColorNewGui4ThPress : SttBar_ConstantModel.TextColorNewDayNormal) : (iqBar{name}Area.pressed ? SttBar_ConstantModel.TextColorNewGui4ThPress : SttBar_ConstantModel.TextColorNewNightNormal))"
            )
        else:
            color_expr = "SttBar_ConstantModel.TextColorGenesisNormal"
        return f"""
    // MOD ioniqapp statusbar button: {name}
    Item {{
        id: iqBar{name}
        visible: ST_DEVICE_WIDTH === 1920
        width: 84
        height: SttBar_ConstantModel.STATUS_BAR_HEIGHT
        x: {x_expr}
        y: 0
        z: 50
        property bool busy: false

        Image {{
            id: iqBar{name}Icon
            anchors.centerIn: parent
            source: "{ui_base}/{img_name}"
            visible: false
        }}

        ColorOverlay {{
            anchors.fill: iqBar{name}Icon
            source: iqBar{name}Icon
            opacity: iqBar{name}.busy ? 0.45 : 1.0
            color: {color_expr}
        }}

        MouseArea {{
            id: iqBar{name}Area
            anchors.fill: parent
            onClicked: {{
                if (iqBar{name}.busy) return
                iqBar{name}.busy = true
                iqBar{name}Busy.restart()
                var xhr = new XMLHttpRequest()
                try {{
                    xhr.open("POST", "http://127.0.0.1:8787{path}", true)
                    xhr.setRequestHeader("Content-Type", "application/x-www-form-urlencoded")
                    xhr.send("{body}")
                }} catch (e) {{}}
            }}
        }}

        Timer {{
            id: iqBar{name}Busy
            interval: 2500
            repeat: false
            onTriggered: iqBar{name}.busy = false
        }}
    }}
"""

    bar_qml = (
        bar_btn(
            "Precond",
            "Math.min(date.x + date.paintedWidth + 100 - width / 2, rightList.x - width - 8)",
            "bar_precond.png",
            "/api/precond/toggle",
            "extra=bar",
        )
        + bar_btn(
            "Carplay",
            "voiceBTN.visible ? Math.min(iqBarPrecond.x + width, rightList.x - width - 8) : 660 - width / 2",
            "bar_carplay.png",
            "/api/carplay/front",
            "",
        )
    )
    return src[:idx] + bar_qml + src[idx:]


def main():
    if len(sys.argv) < 3:
        print(
            f"Usage: {sys.argv[0]} <AppHomeScreen_qml_eco3.0_dir> <out_dir> [AppStandbyClock_qml_eco3.0_dir] [Statusbar_qml_eco3.0_dir] [ui_base_url]",
            file=sys.stderr,
        )
        sys.exit(2)

    qml_dir = sys.argv[1]
    out_dir = sys.argv[2]
    standby_dir = sys.argv[3] if len(sys.argv) >= 4 and sys.argv[3] else ""
    statusbar_dir = sys.argv[4] if len(sys.argv) >= 5 and sys.argv[4] else ""
    ui_base = sys.argv[5] if len(sys.argv) >= 6 else "file:///rw_data/ioniqapp/ui"

    f_menu = os.path.join(qml_dir, "component", "QMenuPageNoDrag.qml")
    f_home = os.path.join(qml_dir, "HomeScreen", "QHMI_HomeScreenMain_Advanced.qml")

    for p in (f_menu, f_home):
        if not os.path.isfile(p):
            raise FileNotFoundError(f"Missing firmware QML file: {p}")

    menu_sha = sha256_file(f_menu)
    home_sha = sha256_file(f_home)

    with open(f_menu, "r", encoding="utf-8") as f:
        menu_patched = patch_menu_page(f.read(), ui_base=ui_base)
    with open(f_home, "r", encoding="utf-8") as f:
        home_patched = patch_home_main(f.read(), ui_base=ui_base)

    os.makedirs(out_dir, exist_ok=True)
    with open(os.path.join(out_dir, "QMenuPageNoDrag.qml"), "w", encoding="utf-8") as f:
        f.write(menu_patched)
    with open(os.path.join(out_dir, "QHMI_HomeScreenMain_Advanced.qml"), "w", encoding="utf-8") as f:
        f.write(home_patched)

    meta_lines = [
        f"STOCK_MENU_SHA={menu_sha}",
        f"STOCK_HOME_SHA={home_sha}",
    ]

    if standby_dir:
        f_cp = os.path.join(standby_dir, "Screen_AppStandbyClock_Confirm_Profile.qml")
        f_cs = os.path.join(standby_dir, "Screen_AppStandbyClock_Confirm.qml")
        for p in (f_cp, f_cs):
            if not os.path.isfile(p):
                raise FileNotFoundError(f"Missing firmware QML file: {p}")
        cp_sha = sha256_file(f_cp)
        cs_sha = sha256_file(f_cs)
        with open(f_cp, "r", encoding="utf-8") as f:
            cp_patched = patch_confirm_profile(f.read())
        with open(f_cs, "r", encoding="utf-8") as f:
            cs_patched = patch_confirm_simple(f.read())
        with open(os.path.join(out_dir, "Screen_AppStandbyClock_Confirm_Profile.qml"), "w", encoding="utf-8") as f:
            f.write(cp_patched)
        with open(os.path.join(out_dir, "Screen_AppStandbyClock_Confirm.qml"), "w", encoding="utf-8") as f:
            f.write(cs_patched)
        meta_lines.append(f"STOCK_CONFIRM_PROFILE_SHA={cp_sha}")
        meta_lines.append(f"STOCK_CONFIRM_SHA={cs_sha}")
        print("  Screen_AppStandbyClock_Confirm_Profile.qml stock sha:", cp_sha[:16])
        print("  Screen_AppStandbyClock_Confirm.qml stock sha:", cs_sha[:16])

    if statusbar_dir:
        f_sb = os.path.join(statusbar_dir, "main.qml")
        if not os.path.isfile(f_sb):
            raise FileNotFoundError(f"Missing firmware Statusbar QML file: {f_sb}")
        sb_sha = sha256_file(f_sb)
        with open(f_sb, "r", encoding="utf-8") as f:
            sb_patched = patch_statusbar(f.read(), ui_base=ui_base)
        with open(os.path.join(out_dir, "Statusbar_main.qml"), "w", encoding="utf-8") as f:
            f.write(sb_patched)
        meta_lines.append(f"STOCK_STATUSBAR_SHA={sb_sha}")
        print("  Statusbar/main.qml stock sha:", sb_sha[:16])

    with open(os.path.join(out_dir, "qml_stock.sha256"), "w", encoding="utf-8") as f:
        f.write("\n".join(meta_lines) + "\n")

    print("Patched QML written to", out_dir)
    print("  QMenuPageNoDrag.qml stock sha:", menu_sha[:16])
    print("  QHMI_HomeScreenMain_Advanced.qml stock sha:", home_sha[:16])


if __name__ == "__main__":
    main()
