.pragma library

// Hyundai starts its Home app with facts about the car, one per argument:
//   -et:8     powertrain: 8 = electric, 0 = petrol / diesel, 16 / 24 = hybrid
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
