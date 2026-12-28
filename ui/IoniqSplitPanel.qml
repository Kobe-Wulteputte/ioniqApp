// IoniqSplitPanel.qml - Live EV Power & Efficiency Split-Screen Dashboard for Gen5W_L.
// Bound non-destructively over the chosen Split-Screen widget QML (Energy, Compass, Clock, or EV).
// Top: live kW power + 5-min bar graph, efficiency + 30-km per-km bar graph, or Next Stop ETA +
// Just-in-Time Battery Preconditioning advisor (tap upper area to cycle; tap efficiency unit or
// period pill to cycle; tap preconditioning button to toggle). Bottom: 6 customizable telemetry
// tiles (tap any tile to cycle through 16 live EV metrics).
// Uses local file:///tmp/ioniq_panel/line + Canvas.save() triggers (NEVER HTTP XMLHttpRequest, which
// would load conflicting libssl inside AppNavi when Navigation hosts the split screen).
import QtQuick 2.0
import "../../../../rw_data/ioniqapp/ui/I18n.js" as I18n
import "../../../../rw_data/ioniqapp/ui/Theme.js" as Theme

Item {
    id: root
    property bool omPanel: true
    property bool omShown: false
    property bool omDay: true
    property bool shown: omShown
    property bool fullSize: (typeof AWModel !== "undefined" && parent && parent.height >= 600) ? (parent.height >= 700)
                          : (typeof ElectricityUseWidgetModelAW !== "undefined") ? !!ElectricityUseWidgetModelAW.fullSize
                          : (typeof CompassWidgetModelAW !== "undefined") ? !!CompassWidgetModelAW.fullSize
                          : (typeof ClockWidgetModelAW !== "undefined") ? !!ClockWidgetModelAW.fullSize
                          : (typeof PHEVWidgetModelAW !== "undefined") ? !!PHEVWidgetModelAW.fullSize
                          : true
    width: 640
    height: (typeof AWModel !== "undefined" && parent && parent.height >= 600) ? parent.height : (fullSize ? 720 : 630)
    property string fontR: (typeof AWModel !== "undefined") ? "AW_FONT_R_NORMAL" : "HKMC_FONT_R"
    property string appLang: "en"
    property bool day: (typeof AWModel !== "undefined" && AWModel.dayNightSuffix !== undefined)
                       ? (AWModel.dayNightSuffix === "#GUI_DAY")
                       : (typeof ElectricityUseWidgetModelAW !== "undefined")
                         ? ElectricityUseWidgetModelAW.isDayLightTheme
                         : omDay
    // Multi-brand palette: Kia Neon (purple) / Kia Blue (Eco cobalt) stay dark; Hyundai follows day/night
    property string activeBrand: "hyundai"
    property bool isKia: activeBrand === "kia" || activeBrand === "kia_blue"
    property var th: Theme.palette(activeBrand, day)
    property color ink: th.splitInk
    property color soft: th.splitSoft
    property color mark: th.splitMark
    property color into: th.splitInto
    property color plate: th.splitPlate
    property color line: th.splitLine

    function tr(text) {
        return I18n.translate(root.appLang, text, Array.prototype.slice.call(arguments, 1))
    }

    property var b: ({})                    // latest telemetry key=value snapshot
    property var ph: []                     // kW, 60 x 5 s
    property var kh: []                     // Wh of each of the last 30 km
    property int khn: 0                     // count of known per-km bars
    property var now: null                  // kW out of battery (negative = charging/regen)
    property var clim: null
    property var elec: null
    property var heater: null               // kW of the battery heater
    property bool chg: (b.chg === 1 && (b.eage === undefined || b.eage < 180)) || b.dc1 === 1
    property bool dcChg: root.chg && (b.dc === 1 || b.dc1 === 1)
    property bool dcManualOverride: false
    property bool showDcView: root.dcChg && !root.dcManualOverride
    onDcChgChanged: root.dcManualOverride = false
    property bool down: false               // ioniq-evpanel box service not answering
    property bool noTrace: false            // waiting for first DLT CAN trace frames
    property double held: 0                 // recent tap timestamp so an older line does not revert it
    property int eu: 0
    property int ep: 0
    property int hd: 0
    property bool pcOptActive: false
    property double pcOptUntil: 0
    property int pcNowTick: 0
    property bool pcActive: (root.pcNowTick >= 0 && Date.now() < root.pcOptUntil) ? root.pcOptActive : (root.b.pcon === 1)
    property int epn: root.per(root.ep) !== null ? root.ep : root.per(0) !== null ? 0 : root.per(2) !== null ? 2 : root.ep
    property var tl: [0, 1, 3, 4, 2, 7]
    property int hit: -1
    property var units: ["kWh/100 km", "km/kWh", "Wh/km", "mi/kWh"]

    function etaText(ns) {
        if (ns === undefined || ns === null || isNaN(ns)) return "--"
        if (ns < 30) return "0"
        var m = Math.max(1, Math.round(ns / 60))
        if (ns < 3600) return "" + m
        var h = Math.floor(m / 60)
        var rm = m % 60
        return h + "h " + (rm < 10 ? "0" : "") + rm
    }

    // E-GMP cold-gate 10->80% DC fast-charge duration curve (minutes vs min cell temperature °C)
    function dcChargeMin(tempC) {
        if (tempC <= 0) return 54
        if (tempC <= 5) return 54 + (42 - 54) * (tempC / 5)
        if (tempC <= 12) return 42 + (32 - 42) * ((tempC - 5) / 7)
        if (tempC <= 17) return 32 + (24 - 32) * ((tempC - 12) / 5)
        if (tempC < 21) return 24 + (18 - 24) * ((tempC - 17) / 4)
        return 18
    }

    // Driving power draw estimate (kW) for SoC cutoff & arrival SoC forecast
    function driveKwEst(o) {
        var whKm = root.per(root.epn)
        if (o.nd > 500 && o.ns > 60 && whKm !== null && !isNaN(whKm) && whKm > 80 && whKm < 450) {
            var spd = (o.nd / 1000) / (o.ns / 3600)
            var est = (whKm * spd) / 1000
            return Math.max(10, Math.min(35, est))
        }
        var sum = 0, cnt = 0
        for (var i = 0; i < root.ph.length; i++) {
            if (root.ph[i] !== null && root.ph[i] > 1) { sum += root.ph[i]; cnt++ }
        }
        if (cnt >= 6) return Math.max(10, Math.min(35, sum / cnt))
        return 18
    }

    // Just-in-Time Battery Preconditioning timing & net charging-time-saved advisor
    function precondAdvice(o, active) {
        var msoc = (o.msoc !== undefined && !isNaN(o.msoc) && o.msoc >= 10 && o.msoc <= 50) ? Math.round(o.msoc) : 20
        var hasTemp = (o.temp !== undefined && !isNaN(o.temp))
        var T = hasTemp ? o.temp : null
        var hasSoc = (o.soc !== undefined && !isNaN(o.soc))
        var soc = hasSoc ? o.soc : null
        var hasEta = (o.ns !== undefined && !isNaN(o.ns))

        if (active) {
            var el = (o.pcon === 1 && o.pcel !== undefined && !isNaN(o.pcel)) ? o.pcel : 0
            var maxS = (o.pcmax !== undefined && !isNaN(o.pcmax) && o.pcmax >= 1800) ? o.pcmax : 1800
            var rem = Math.max(1, Math.ceil((maxS - el) / 60))
            return {
                state: "active",
                accent: true,
                title: tr("Preconditioning active · %1 min left", rem),
                sub: hasTemp ? (T + " °C → 21 °C") : "",
                tStart: 0,
                tHeat: 0,
                tCut: 0,
                saveMin: 0
            }
        }
        if (!hasTemp) {
            return {
                state: "notemp",
                accent: false,
                title: tr("Waiting for battery temperature"),
                sub: "",
                tStart: -1,
                tHeat: 0,
                tCut: 0,
                saveMin: 0
            }
        }
        if (T >= 21) {
            return {
                state: "warm",
                accent: true,
                title: tr("No preconditioning needed (%1 °C)", Math.round(T)),
                sub: "",
                tStart: -1,
                tHeat: 0,
                tCut: 0,
                saveMin: 0
            }
        }
        if (hasSoc && soc <= msoc) {
            return {
                state: "lowsoc",
                accent: false,
                title: tr("Below %1% BMS limit", msoc),
                sub: "",
                tStart: -1,
                tHeat: 0,
                tCut: 0,
                saveMin: 0
            }
        }

        var tHeat = Math.min(30, Math.ceil((21 - T) / 0.4))
        if (!hasEta) {
            return {
                state: "noroute",
                accent: false,
                title: tr("Ready · ~%1 min warm-up (%2 °C)", tHeat, Math.round(T)),
                sub: "",
                tStart: -1,
                tHeat: tHeat,
                tCut: 0,
                saveMin: 0
            }
        }

        var tArr = Math.max(0, o.ns / 60)
        var pDrvKw = root.driveKwEst(o)
        var packWhPerPct = (o.e > 1000 && hasSoc && soc > 5) ? (o.e / soc) : 740
        var tCut = 1e6
        var tActualHeat = tHeat
        if (hasSoc) {
            var eAvailWh = Math.max(0, (soc - msoc) * packWhPerPct)
            var eFullHeatWh = (pDrvKw + 4.8) * 1000 * (tHeat / 60)
            if (eAvailWh <= eFullHeatWh) {
                tActualHeat = eAvailWh / ((pDrvKw + 4.8) * 1000 / 60)
                tCut = tActualHeat
            } else {
                tActualHeat = tHeat
                tCut = (eAvailWh - 4.8 * 1000 * (tHeat / 60)) / (pDrvKw * 1000 / 60)
            }
        }

        var tEnd = Math.min(tArr, tCut)
        var tStart = Math.max(0, Math.round(tEnd - tActualHeat))
        var actualRun = Math.max(0, Math.min(tActualHeat, tEnd))

        var arrSoc = hasSoc ? Math.max(5, soc - (tArr * pDrvKw / 60) / (packWhPerPct / 1000)) : 20
        var tgtSoc = (o.tsoc !== undefined && !isNaN(o.tsoc) && o.tsoc >= 50 && o.tsoc <= 100) ? o.tsoc : 80
        var scale = Math.max(0.35, Math.min(1.15, (tgtSoc - arrSoc) / 70))
        var heatedTemp = Math.max(T, Math.min(21, T + 0.4 * actualRun) - 0.12 * Math.max(0, tArr - tEnd))
        var saveMin = (root.dcChargeMin(T) - root.dcChargeMin(heatedTemp)) * scale - (4.8 * actualRun / 60) / 3.2

        if (actualRun < 3) {
            return {
                state: "short",
                accent: false,
                title: tr("Too close / low SoC for net gain"),
                sub: "",
                tStart: 0,
                tHeat: tHeat,
                tCut: tCut,
                saveMin: saveMin
            }
        }
        if (tStart <= 0) {
            return {
                state: "now",
                accent: true,
                title: tr("Start now"),
                sub: saveMin >= 2 ? tr("Saves ~%1 min charging", Math.round(saveMin))
                                  : tr("~%1 min heating", Math.round(actualRun)),
                tStart: 0,
                tHeat: tHeat,
                tCut: tCut,
                saveMin: saveMin
            }
        }
        var cutPrefix = (tCut < tArr - 1) ? tr("%1% cutoff · ", msoc) : ""
        var gainStr = saveMin >= 2 ? tr("Saves ~%1 min", Math.round(saveMin))
                                   : tr("~%1 min warm-up", Math.round(actualRun))
        return {
            state: "wait",
            accent: false,
            title: tr("Start in %1 min", tStart),
            sub: cutPrefix + gainStr,
            tStart: tStart,
            tHeat: tHeat,
            tCut: tCut,
            saveMin: saveMin
        }
    }

    property var advice: root.precondAdvice(root.b, root.pcActive)

    // E-GMP BMS max DC charge power estimate (kW) from min cell temperature and SoC
    function bmsEstMaxKw(tempC, soc) {
        var tCap = 235
        if (tempC !== undefined && tempC !== null && !isNaN(tempC)) {
            if (tempC <= 0) tCap = 55
            else if (tempC < 5) tCap = 55 + (80 - 55) * (tempC / 5)
            else if (tempC < 10) tCap = 80 + (110 - 80) * ((tempC - 5) / 5)
            else if (tempC < 15) tCap = 110 + (150 - 110) * ((tempC - 10) / 5)
            else if (tempC < 18) tCap = 150 + (190 - 150) * ((tempC - 15) / 3)
            else if (tempC < 20) tCap = 190 + (235 - 190) * ((tempC - 18) / 2)
        }
        var sCap = 235
        if (soc !== undefined && soc !== null && !isNaN(soc)) {
            if (soc <= 55) sCap = 235
            else if (soc < 65) sCap = 235 + (195 - 235) * ((soc - 55) / 10)
            else if (soc < 75) sCap = 195 + (150 - 195) * ((soc - 65) / 10)
            else if (soc < 80) sCap = 150 + (130 - 150) * ((soc - 75) / 5)
            else if (soc < 85) sCap = 130 + (75 - 130) * ((soc - 80) / 5)
            else if (soc < 90) sCap = 75 + (45 - 75) * ((soc - 85) / 5)
            else if (soc < 95) sCap = 45 + (25 - 45) * ((soc - 90) / 5)
            else sCap = 25
        }
        return Math.round(Math.min(tCap, sCap))
    }

    // Live DC / HPC charging diagnostics & bottleneck classifier (#62)
    function dcInfo(o) {
        var evsePwr = (o.ev > 0 && o.ea > 0) ? (o.ev * o.ea / 1000) : null
        var actualKw = (o.ckw !== undefined && !isNaN(o.ckw) && o.ckw > 0) ? o.ckw
                     : (evsePwr !== null ? evsePwr
                     : (o.pnet !== undefined && !isNaN(o.pnet) && o.pnet > 0) ? o.pnet
                     : (o.pkw !== undefined && !isNaN(o.pkw) && o.pkw > 0) ? o.pkw : null)
        var packKw = (o.pnet !== undefined && !isNaN(o.pnet) && o.pnet > 0) ? o.pnet : null
        var auxKw = (actualKw !== null && packKw !== null && actualKw > packKw + 0.3) ? (actualKw - packKw) : 0
        var evseMaxKw = (o.emax !== undefined && !isNaN(o.emax) && o.emax > 0) ? o.emax : 0
        var evseMaxV = (o.emv !== undefined && !isNaN(o.emv) && o.emv > 0) ? Math.round(o.emv) : 0
        var bmsKw = root.bmsEstMaxKw(o.temp, o.soc)
        var hasTemp = (o.temp !== undefined && !isNaN(o.temp))
        var hasSoc = (o.soc !== undefined && !isNaN(o.soc))
        var remMin = (o.qmin !== undefined && !isNaN(o.qmin) && o.qmin > 0) ? Math.round(o.qmin)
                   : (o.left !== undefined && !isNaN(o.left) && o.left > 0) ? Math.round(o.left) : 0
        var tgtSoc = (o.tsoc_c !== undefined && !isNaN(o.tsoc_c) && o.tsoc_c > 0) ? Math.round(o.tsoc_c)
                   : (o.tsoc !== undefined && !isNaN(o.tsoc) && o.tsoc > 0) ? Math.round(o.tsoc) : 80

        var limitTitle = tr("DC fast charging")
        var accent = true
        if (actualKw !== null && actualKw > 2) {
            if (evseMaxV > 0 && evseMaxV < 550 && actualKw >= 95) {
                limitTitle = tr("400V booster limited")
                accent = false
            } else if (evseMaxKw > 0 && (actualKw >= evseMaxKw - 6 || evseMaxKw < bmsKw - 15)) {
                limitTitle = tr("Charger limited")
                accent = false
            } else if (o.cdrt > 0) {
                limitTitle = tr("Charger derating")
                accent = false
            } else if (hasTemp && o.temp < 20 && (evseMaxKw <= 0 || actualKw < evseMaxKw - 12)) {
                limitTitle = tr("Car limited (cold battery)")
                accent = false
            } else if (hasSoc && o.soc >= 55 && (evseMaxKw <= 0 || actualKw < evseMaxKw - 12)) {
                limitTitle = tr("Car limited (SoC taper)")
                accent = false
            }
        }

        var limitSub = ""
        if (evseMaxKw > 0 && evseMaxV > 0) {
            limitSub = tr("Charger max %1 kW (%2V) · BMS ~%3 kW", Math.round(evseMaxKw), evseMaxV, bmsKw)
        } else if (evseMaxKw > 0) {
            limitSub = tr("Charger max %1 kW · BMS ~%2 kW", Math.round(evseMaxKw), bmsKw)
        } else {
            limitSub = tr("BMS est. max ~%1 kW", bmsKw)
        }

        var detailLine = ""
        if (packKw !== null && auxKw >= 0.4) {
            detailLine = tr("Pack %1 kW · Aux %2 kW", root.num(packKw, 1), root.num(auxKw, 1))
        } else if (o.ev > 0 && o.ea > 0) {
            detailLine = Math.round(o.ev) + "V · " + Math.round(o.ea) + "A"
        } else if (packKw !== null) {
            detailLine = tr("Pack %1 kW", root.num(packKw, 1))
        }

        var socStr = hasSoc ? (Math.round(o.soc) + "% → " + tgtSoc + "%") : ""
        return {
            actualKw: actualKw,
            limitTitle: limitTitle,
            limitSub: limitSub,
            detailLine: detailLine,
            socStr: socStr,
            remMin: remMin,
            soc: hasSoc ? o.soc : 0,
            tgtSoc: tgtSoc,
            accent: accent
        }
    }

    property var dc: root.dcInfo(root.b)

    function num(v, d) {
        return (v === null || v === undefined || isNaN(v))
               ? "--"
               : (Math.abs(v) < 0.5 * Math.pow(10, -d) ? 0 : v).toFixed(d)
    }

    // Wh/km -> chosen efficiency unit
    function eff(w) {
        if (w === null || w === undefined || isNaN(w)) return "--"
        if (root.eu === 0) return root.num(w / 10, 1)
        if (root.eu === 2) return root.num(w, 0)
        return w < 10 ? "--" : root.num((root.eu === 1 ? 1000 : 621.4) / w, 1)
    }

    property bool driving: b.dk >= 0.5
    function per(p) {
        if (p === 1) return root.driving ? b.dw / b.dk : b.ldr ? 10000 / b.ldr : null
        if (p === 2) return b.avg ? 10000 / b.avg : null
        return b.km >= 2 && b.use > 0 ? b.use / b.km : null
    }

    function perName(p) {
        if (p === 1) return root.driving ? tr("This drive") : tr("Last drive")
        if (p === 2) return tr("Since charge")
        return b.km >= 2 ? tr("Last %1 km", root.num(b.km, 0)) : tr("Latest")
    }

    function deg(v) { return [v === undefined || isNaN(v) ? "--" : "" + v, "°C"] }
    // Coldest / warmest part of the battery, only the coldest without the bridge
    function packTemp(o) { return o.tmax > o.temp ? [o.temp + " / " + o.tmax, "°C"] : root.deg(o.temp) }

    property int tiles: 16
    function tile(i) {
        var o = root.b
        var ts = (o.tsoc !== undefined && !isNaN(o.tsoc)) ? o.tsoc : 100
        switch (i) {
        case 0:  return [tr("Charge"), root.num(o.soc, 1), "%"]
        case 1:  return [tr("Range"), (o.range === undefined || isNaN(o.range)) ? "--" : "" + o.range, "km"]
        case 2:  return [root.perName(root.epn), root.eff(root.per(root.epn)), root.units[root.eu]]
        case 3:  return [tr("Battery temp")].concat(root.packTemp(o))
        case 4:  return [tr("Outside")].concat(root.deg(o.ot))
        case 5:  return [tr("Climate"), root.num(root.clim, 1), "kW"]
        case 6:  return [tr("Energy left"), o.e === undefined ? "--" : root.num(o.e / 1000, 1), "kWh"]
        case 7:  return [tr("Climate off gain"), (o.more === undefined || isNaN(o.more)) ? "--" : "+" + o.more, "km"]
        case 8:  return [tr("Trip distance"), o.dk === undefined ? "--" : root.num(o.dk, 1), "km"]
        case 9:  return [tr("Trip energy"), o.dw === undefined ? "--" : root.num(o.dw / 1000, 1), "kWh"]
        case 10: return [tr("Regen braking"), o.reg === undefined ? "--" : root.num(o.reg / 1000, 1), "kWh"]
        case 11: return [tr("Electronics"), root.num(root.elec, 1), "kW"]
        case 12: return [root.chg ? tr("Time left") : tr("Fast charge → %1%", ts), root.num(root.chg ? o.left : o.fc, 0), "min"]
        case 13: return [tr("Range at %1%", ts), (o.tgt === undefined || isNaN(o.tgt)) ? "--" : "" + o.tgt, "km"]
        case 15: return [tr("Battery conditioning"), root.num(root.heater, 1), "kW"]
        default: return o.v12 > 0 ? [tr("12V battery"), root.num(o.v12, 1), "V"]
                                  : [tr("12V battery"), (o.b12 === undefined || isNaN(o.b12)) ? "--" : "" + o.b12, "%"]
        }
    }

    function readLangOnce() {
        var xhr = new XMLHttpRequest()
        xhr.onreadystatechange = function() {
            if (xhr.readyState !== XMLHttpRequest.DONE) return
            var m = /(^|\n)LANG=([a-z]+)/.exec("" + xhr.responseText)    // not DETECTED_LANG=
            if (m && I18n.isSupported(m[2])) root.appLang = m[2]
        }
        try { xhr.open("GET", "file:///rw_data/ioniqapp/settings.conf", true); xhr.send(null) } catch (e) {}
    }

    // Local file:// read (safe inside AppNavi; avoids HTTP libssl conflict)
    function readBrandOnce() {
        var xhr = new XMLHttpRequest()
        xhr.onreadystatechange = function() {
            if (xhr.readyState !== XMLHttpRequest.DONE) return
            var b = ("" + xhr.responseText).replace(/\s+/g, "").toLowerCase()
            if (b === "kia" || b === "kia_blue" || b === "hyundai") root.activeBrand = b
        }
        try { xhr.open("GET", "file:///rw_data/ioniqapp/brand", true); xhr.send(null) } catch (e) {}
    }

    Component.onCompleted: {
        root.readLangOnce()
        root.readBrandOnce()
        root.read(false)
    }
    onShownChanged: {
        if (typeof ElectricityUseWidgetModelAW !== "undefined")
            ElectricityUseWidgetModelAW.requestSetPowerConsumptionTimer(root.shown)
        if (root.shown) { root.poll(); root.tick() }
    }
    Component.onDestruction: {
        if (typeof ElectricityUseWidgetModelAW !== "undefined")
            ElectricityUseWidgetModelAW.requestSetPowerConsumptionTimer(false)
    }
    Timer { interval: 1000; repeat: true; running: root.shown; onTriggered: root.tick() }
    Timer { interval: 3000; repeat: true; running: root.shown; onTriggered: root.poll() }
    Timer { id: hitOff; interval: 180; onTriggered: root.hit = -1 }

    function list(s) {
        var w = s.split(","), r = []
        for (var i = 0; i < w.length; i++) r.push(w[i] === "-" ? null : parseFloat(w[i]))
        return r
    }

    Canvas { id: note; width: 2; height: 2; contextType: "2d"; onAvailableChanged: if (root.shown) root.poll() }
    function poll() { note.save("/tmp/ioniq_panel/see.png"); answer.restart() }
    Timer { id: answer; interval: 1200; onTriggered: root.read(true) }
    property int seen: -1
    property int miss: 0
    function read(fromPoll) {
        var xhr = new XMLHttpRequest()
        xhr.onreadystatechange = function() {
            if (xhr.readyState !== XMLHttpRequest.DONE) return
            var txt = ("" + xhr.responseText).replace(/\s+$/, "")
            if (!txt) { if (fromPoll) { root.miss = root.miss + 1; root.down = (root.miss >= 2) } return }
            var o = {}, c = {}, w = txt.split(" ")
            for (var i = 0; i < w.length; i++) {
                var p = w[i].split("=")
                if (p.length === 2 && p[1] !== "") { o[p[0]] = parseFloat(p[1]); c[p[0]] = p[1] }
            }
            if (c.lang && I18n.isSupported(c.lang)) root.appLang = c.lang
            if (o.n === undefined) { if (fromPoll) { root.miss = root.miss + 1; root.down = (root.miss >= 2) } return }
            if (o.n === root.seen) {
                if (fromPoll) { root.miss = root.miss + 1; root.down = (root.miss >= 2) }
                return
            }
            root.miss = 0; root.down = false
            root.noTrace = (c.err === "no-trace")
            root.seen = o.n; root.b = o
            if (c.ph) root.ph = root.list(c.ph)
            else if (c.scan !== "1") root.ph = []
            if (c.kh) root.kh = root.list(c.kh)
            else if (c.scan !== "1") root.kh = []
            root.khn = root.kh.filter(function(x) { return x !== null }).length
            root.tick()
            if (Date.now() - root.held < 4000) return
            if (!isNaN(o.eu)) root.eu = o.eu % 4
            if (!isNaN(o.ep)) root.ep = o.ep % 3
            if (!isNaN(o.hd)) root.hd = o.hd % 3
            var l = c.tl ? c.tl.split(".") : []
            if (l.length === 6) {
                for (i = 0; i < 6; i++) l[i] = (parseInt(l[i], 10) || 0) % root.tiles
                root.tl = l
            }
        }
        try { xhr.open("GET", "file:///tmp/ioniq_panel/line", true); xhr.send(null) } catch (e) { root.down = true }
    }

    function keep(k, v) { root.held = Date.now(); note.save("/tmp/ioniq_panel/" + k + "_" + v + ".png") }
    function togglePrecond() {
        root.pcOptActive = !root.pcActive
        root.pcOptUntil = Date.now() + 3000
        root.pcNowTick = root.pcNowTick + 1
        note.save("/tmp/ioniq_panel/pc_toggle.png")
        answer.restart()
    }
    function kw(v, w) { return typeof v === "number" && !isNaN(v) && v >= 0 ? v / 1000 : (w === undefined || isNaN(w)) ? null : w / 1000 }
    function tick() {
        root.pcNowTick = root.pcNowTick + 1
        var m = (typeof ElectricityUseWidgetModelAW !== "undefined") ? ElectricityUseWidgetModelAW : null
        var o = (root.b.eage === undefined || root.b.eage < 120) ? root.b : ({})
        var okw = (o.kwage === undefined || o.kwage < 120) ? o.kw : undefined
        var d = (m && typeof m.drivingPwrInstant === "number" && m.drivingPwrInstant > -512) ? m.drivingPwrInstant : okw
        var noCar = !m || (m.heatPwrInstant < 0 && m.batteryPwrInstant < 0)
        var h = noCar
                ? ((o.htw || 0) + (o.bcw || 0)) / 1000
                : (Math.max(0, m.heatPwrInstant || 0) + Math.max(0, m.batteryPwrInstant || 0)) / 1000
        // Battery heater from the bridge: the car's own value stays behind while parked
        if (root.b.heat > 0) h = root.b.heat / 1000
        else if (root.b.heat === 0) h = Math.max(0, (m ? m.batteryPwrInstant : o.bcw) || 0) / 1000
        root.heater = noCar && root.b.heat === undefined && o.htw === undefined && o.bcw === undefined ? null : h
        root.clim = root.kw(m ? m.consumptionPwr : -1, o.clw)
        root.elec = root.kw(m ? m.electricPwrInstant : -1, o.elw)
        root.now = root.chg
                   ? (root.b.pnet > 0 ? -root.b.pnet : root.dc.actualKw !== null ? -root.dc.actualKw : (root.b.pkw === undefined ? null : -root.b.pkw))
                   : (d === undefined || isNaN(d) ? null : d + (root.clim || 0) + (root.elec || 0) + h)
    }

    // Forwarded tap from QHMI_RingList / QHMI_RingList4G
    function omTap(x, y) {
        y -= area.y
        if (y >= 336) {
            var i = Math.floor((y - 336) / 94) * 2 + (x >= 312 ? 1 : 0)
            if (i < 0 || i > 5 || x > 595) return
            var l = root.tl.slice(0), n = l[i]
            do n = (n + 1) % root.tiles; while (l.indexOf(n) >= 0)
            l[i] = n; root.tl = l; root.hit = i; hitOff.restart(); root.keep("tl", l.join("."))
        } else if (root.showDcView) {
            root.dcManualOverride = true
            root.hd = 1; root.keep("hd", 1)
        } else if (root.hd === 1 && y < 160 && x < 330) {
            root.eu = (root.eu + 1) % 4; root.keep("eu", root.eu)
        } else if (root.hd === 1 && y < 160) {
            var e = (root.epn + 1) % 3
            while (root.per(e) === null && e !== root.epn) e = (e + 1) % 3
            root.ep = e; root.keep("ep", e)
        } else if (root.hd === 2 && y >= 232 && y <= 302 && x >= 40 && x <= 580) {
            root.togglePrecond()
        } else {
            var nxt = (root.hd + 1) % 3
            if (root.dcChg && nxt === 0) {
                root.dcManualOverride = false
            }
            root.hd = nxt; root.keep("hd", root.hd)
        }
    }

    Item {
        id: area
        width: 640; height: 630; y: root.fullSize ? 45 : 0

        Text {
            x: 40; y: 30; font.family: root.fontR; font.pixelSize: 26; color: root.soft
            text: root.showDcView ? tr("DC fast charging")
                : root.hd === 2
                  ? (root.b.nchg === 1
                     ? (root.b.nkw > 0 ? tr("Next charger · %1 kW", Math.round(root.b.nkw)) : tr("Next charger"))
                     : tr("Next stop"))
                  : root.hd === 1 ? tr("Consumption")
                  : root.chg ? tr("Charging") : tr("Power now")
        }
        Text {
            id: big; x: 40; y: 58; font.family: root.fontR
            font.pixelSize: (!root.showDcView && root.hd === 2 && root.b.ns >= 3600) ? 68 : 82
            color: (root.showDcView || (root.hd === 0 && root.now < 0)) ? root.into : root.ink
            text: root.showDcView ? root.num(root.dc.actualKw, 1)
                : root.hd === 2 ? root.etaText(root.b.ns)
                : root.hd === 1 ? root.eff(root.per(root.epn))
                : root.num(root.now === null ? null : Math.abs(root.now), 1)
        }
        Rectangle {
            visible: !root.showDcView && root.hd === 1
            x: unit.x - 12; y: unit.y - 6; width: unit.width + 24; height: unit.height + 12
            radius: 10; color: root.plate
        }
        Text {
            id: unit
            anchors.left: big.right; anchors.leftMargin: (!root.showDcView && root.hd === 1) ? 24 : 12
            anchors.baseline: big.baseline
            font.family: root.fontR; font.pixelSize: 28; color: root.soft
            text: root.showDcView ? "kW"
                : root.hd === 2 ? tr("min") : root.hd === 1 ? root.units[root.eu] : "kW"
        }
        Rectangle {
            visible: !root.showDcView && root.hd === 1
            x: side.x - 12; y: side.y - 6; width: side.width + 24; height: side.height + 12
            radius: 10; color: root.plate
        }
        Text {
            id: side
            anchors.right: parent.right; anchors.rightMargin: (!root.showDcView && root.hd === 1) ? 72 : 60
            y: 34; font.family: root.fontR; font.pixelSize: 24; color: root.soft
            text: root.showDcView
                ? (root.dc.remMin > 0 ? tr("%1 min left", root.dc.remMin) : root.dc.socStr)
                : root.hd === 2
                ? ((root.b.nd !== undefined && !isNaN(root.b.nd) && root.b.nd > 0)
                   ? (root.num(root.b.nd / 1000, root.b.nd >= 10000 ? 0 : 1) + " km") : "")
                : root.hd === 1 ? root.perName(root.epn)
                : root.chg && root.b.left ? tr("%1 min left", root.num(root.b.left, 0))
                : root.now === null ? ""
                : root.now <= -0.05 ? tr("into battery")
                : root.now >= 0.05 ? tr("from battery") : ""
        }

        // Single Canvas bar chart: upward = drawn/used, downward (cyan) = regenerated/charging
        Canvas {
            id: graph
            visible: !root.showDcView && root.hd !== 2
            x: 40; y: 168; width: 540; height: 126
            property var v: root.hd === 1 ? root.kh : root.ph
            property bool day: root.day
            property real mean: -1
            onVChanged: {
                var s = 0, c = 0
                for (var i = 0; v && i < v.length; i++) if (v[i] !== null) { s += v[i]; c++ }
                mean = root.hd === 1 && c > 1 ? s / c : -1
                requestPaint()
            }
            onDayChanged: requestPaint()
            onPaint: {
                var g = getContext("2d"), n = root.hd === 1 ? 30 : 60, u = 0, d = 0, i, w = width / n
                if (!g) return
                g.clearRect(0, 0, width, height)
                for (i = 0; v && i < v.length; i++) { u = Math.max(u, v[i] || 0); d = Math.max(d, -(v[i] || 0)) }
                if (root.hd === 1) { u = Math.min(500, Math.max(150, u)); d = Math.min(150, d) }
                else if (u + d < 5) { if (d > u) d = 5 - u; else u = 5 - d }
                var k = (height - 2) / (u + d), y0 = Math.round(u * k)
                for (i = 0; v && i < v.length; i++) {
                    if (!v[i]) continue
                    var h = Math.max(2, Math.min(Math.abs(v[i]), v[i] > 0 ? u : d) * k)
                    g.fillStyle = v[i] > 0 ? root.mark : root.into
                    g.fillRect(Math.round((i + n - v.length) * w), v[i] > 0 ? y0 - h : y0 + 1, Math.round(w) - 2, h)
                }
                g.fillStyle = root.line; g.fillRect(0, y0, width, 1)
                if (mean > 0) {
                    g.fillStyle = root.ink; g.globalAlpha = 0.55
                    g.fillRect(0, Math.round(y0 - mean * k), width, 2)
                    g.globalAlpha = 1
                }
            }
        }

        // Live DC / HPC Fast-Charging Diagnostic View (#62)
        Rectangle {
            id: dcLimitCard
            visible: root.showDcView
            x: 40; y: 162; width: 540; height: 64; radius: 12
            color: root.plate
            Rectangle {
                x: 12; y: 11; width: 5; height: 42; radius: 3
                color: root.dc.accent ? root.into : root.mark
            }
            Text {
                x: 28; y: 8; width: 496
                wrapMode: Text.NoWrap; elide: Text.ElideRight
                font.family: root.fontR; font.pixelSize: 23; color: root.ink
                text: root.dc.limitTitle
            }
            Text {
                x: 28; y: 36; width: 496
                wrapMode: Text.NoWrap; elide: Text.ElideRight
                font.family: root.fontR; font.pixelSize: 19; color: root.soft
                text: root.dc.limitSub
            }
        }
        Rectangle {
            id: dcDetailCard
            visible: root.showDcView
            x: 40; y: 234; width: 540; height: 64; radius: 12
            color: root.plate
            Text {
                x: 16; y: 8; width: 320
                wrapMode: Text.NoWrap; elide: Text.ElideRight
                font.family: root.fontR; font.pixelSize: 21; color: root.ink
                text: root.dc.detailLine ? root.dc.detailLine : root.dc.socStr
            }
            Text {
                visible: !!root.dc.detailLine && !!root.dc.socStr
                anchors.right: parent.right; anchors.rightMargin: 16; y: 8
                font.family: root.fontR; font.pixelSize: 21; color: root.soft
                text: root.dc.socStr
            }
            Rectangle {
                x: 16; y: 42; width: 508; height: 10; radius: 5
                color: root.line
                Rectangle {
                    height: parent.height; radius: 5
                    width: Math.max(8, Math.min(parent.width, parent.width * (root.dc.soc / 100)))
                    color: root.into
                }
            }
        }
        Text {
            visible: root.showDcView
            x: 40; y: 304; font.family: root.fontR; font.pixelSize: 19; color: root.soft
            text: root.down ? tr("Telemetry service offline") : tr("Tap header to switch view")
        }

        // Just-in-Time Battery Preconditioning Advisor Card + 1-Tap Toggle Button (hd === 2)
        Rectangle {
            id: advCard
            visible: !root.showDcView && root.hd === 2
            x: 40; y: 162; width: 540; height: 64; radius: 12
            color: root.plate
            Rectangle {
                x: 12; y: 11; width: 5; height: 42; radius: 3
                color: root.advice.accent ? root.into : root.mark
            }
            Text {
                id: advTitle
                x: 28; y: root.advice.sub ? 8 : 18; width: 496
                wrapMode: Text.NoWrap; elide: Text.ElideRight
                font.family: root.fontR; font.pixelSize: 23; color: root.ink
                text: root.advice.title
            }
            Text {
                id: advSub
                visible: !!root.advice.sub
                x: 28; y: 36; width: 496
                wrapMode: Text.NoWrap; elide: Text.ElideRight
                font.family: root.fontR; font.pixelSize: 19; color: root.soft
                text: root.advice.sub
            }
        }
        Rectangle {
            id: pcBtn
            visible: !root.showDcView && root.hd === 2
            x: 40; y: 234; width: 540; height: 64; radius: 12
            color: root.pcActive ? root.into : root.plate
            border.color: root.pcActive ? root.into : root.line
            border.width: 2
            Text {
                id: pcBtnText
                anchors.centerIn: parent
                width: 504; horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.NoWrap; elide: Text.ElideRight
                font.family: root.fontR; font.pixelSize: 24
                color: root.pcActive ? "#FFFFFF" : root.ink
                text: root.pcActive ? tr("Stop battery preconditioning") : tr("Start battery preconditioning")
            }
        }
        Text {
            visible: !root.showDcView && root.hd === 2
            x: 40; y: 304; font.family: root.fontR; font.pixelSize: 19; color: root.soft
            text: root.down ? tr("Telemetry service offline") : tr("Tap header to switch view")
        }

        Text {
            visible: !root.showDcView && root.hd !== 2
            x: 40; y: 300; font.family: root.fontR; font.pixelSize: 20; color: root.soft
            text: root.down ? tr("Telemetry service offline")
                : root.noTrace ? tr("Waiting for CAN data")
                : root.b.scan === 1 ? tr("Reading vehicle log...")
                : root.hd === 1 ? (root.khn > 1 ? tr("Last %1 km (per km)", root.khn)
                                   : root.khn === 1 ? tr("Last 1 km")
                                   : tr("Shown per km once driving"))
                : tr("Last 5 minutes")
        }
        Text {
            visible: !root.showDcView && root.hd !== 2
            anchors.right: graph.right; y: 300; font.family: root.fontR; font.pixelSize: 20; color: root.soft
            text: {
                if (root.hd === 1) return graph.mean > 0 ? tr("avg %1", root.eff(graph.mean)) : ""
                var u = 0, d = 0
                for (var i = 0; i < root.ph.length; i++) {
                    u = Math.max(u, root.ph[i] || 0)
                    d = Math.max(d, -(root.ph[i] || 0))
                }
                return (u >= 0.5 ? tr("peak %1 kW", Math.round(u)) : "")
                     + (u >= 0.5 && d >= 0.5 ? ", " : "")
                     + (d >= 0.5 ? tr("in %1 kW", Math.round(d)) : "")
            }
        }

        Repeater {
            model: 6
            Rectangle {
                property var t: root.tile(root.tl[index])
                x: index % 2 ? 315 : 40; y: 338 + Math.floor(index / 2) * 94
                width: 265; height: 86; radius: 12
                color: root.hit === index ? root.line : root.plate
                Text {
                    x: 16; y: 8; width: 240
                    wrapMode: Text.NoWrap; elide: Text.ElideRight
                    font.family: root.fontR; font.pixelSize: 22; color: root.soft; text: parent.t[0]
                }
                Text {
                    id: val; x: 16; y: 34
                    font.family: root.fontR; font.pixelSize: 38; color: root.ink; text: parent.t[1]
                }
                Text {
                    anchors.left: val.right; anchors.leftMargin: 8; anchors.baseline: val.baseline
                    font.family: root.fontR; font.pixelSize: 22; color: root.soft; text: parent.t[2]
                }
            }
        }
    }
}
