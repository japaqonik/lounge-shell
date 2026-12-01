.pragma library
// Translates key events to launcher actions using Config.keys.

var aliases = {
    "XF86Back": "Back",
    "XF86HomePage": "HomePage",
    "XF86Forward": "Forward",
    "BackSpace": "Backspace",
    "KP_Enter": "Enter",
    "Prior": "PageUp",
    "Next": "PageDown"
};

function keyCode(qt, name) {
    var n = aliases[name] || name;
    var code = qt["Key_" + n];
    return code === undefined ? -1 : code;
}

// Returns the action name for a key event, or "" when the key is not mapped.
function actionFor(qt, keysConfig, key, modifiers) {
    // Ignore combinations with Ctrl/Alt/Meta (labwc owns those, e.g. Alt+Home).
    var blocking = qt.ControlModifier | qt.AltModifier | qt.MetaModifier;
    if (modifiers & blocking)
        return "";
    for (var action in keysConfig) {
        var names = keysConfig[action] || [];
        for (var i = 0; i < names.length; i++) {
            if (keyCode(qt, names[i]) === key)
                return action;
        }
    }
    return "";
}

var actions = ["up", "down", "left", "right", "accept", "back", "pageUp", "pageDown", "home"];
