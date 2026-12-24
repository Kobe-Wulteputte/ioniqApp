.pragma library

// Hyundai starts its Home app with facts about the car, one per argument:
//   -et:8                    powertrain: 8 = electric, 0 = petrol / diesel, 16 / 24 = hybrid
//   -pitch:0.1269x0.1269     size of a screen pixel in mm: 0.1269 = 10.25 inch screen, 0.1521 = 12.3 inch screen
// Pass Qt.application.arguments. Returns "" when the argument is missing.
function launchArg(args, name) {
    var prefix = "-" + name + ":";
    for (var i = 0; i < args.length; i++) {
        if (args[i].indexOf(prefix) === 0) return args[i].substring(prefix.length);
    }
    return "";
}

// Unknown counts as electric, so nothing is hidden unless the car says it is not (same rule as ioniq-vehicle.sh)
function isElectric(args) {
    var et = launchArg(args, "et");
    return et === "" || et === "8";
}

// The 10.25 inch screen has as many pixels as the 12.3 inch one, so everything is a sixth smaller
function isSmallScreen(args) {
    var mm = parseFloat(launchArg(args, "pitch"));
    return mm > 0 && mm < 0.14;
}

// Small texts grow on the small screen; from 28 px up they are readable on both
function fontSize(px, smallScreen) {
    return smallScreen ? px + (px < 25 ? 4 : px < 28 ? 3 : 0) : px;
}
