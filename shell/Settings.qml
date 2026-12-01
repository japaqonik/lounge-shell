pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

// User settings stored in ~/.config/lounge/settings.json ($LOUNGE_SETTINGS).
// Holds raw values only; Config merges them over the config.js defaults.
Singleton {
    id: root

    readonly property string path: Quickshell.env("LOUNGE_SETTINGS")
        || (Quickshell.env("HOME") + "/.config/lounge/settings.json")
    property var data: ({})
    // false when the file exists but cannot be parsed; writes are refused then
    // so that a hand-edited file is never clobbered.
    property bool valid: true
    property bool ready: false

    function _clone(v) {
        return JSON.parse(JSON.stringify(v === undefined ? null : v));
    }

    function parse(text) {
        const t = (text || "").trim();
        if (t === "") {
            data = {};
            valid = true;
        } else {
            try {
                const parsed = JSON.parse(t);
                data = (parsed && typeof parsed === "object" && !Array.isArray(parsed)) ? parsed : {};
                valid = true;
            } catch (e) {
                console.error("lounge: cannot parse " + path + ": " + e);
                data = {};
                valid = false;
            }
        }
        ready = true;
    }

    // get("display.mode", fallback)
    function get(keyPath, fallback) {
        let cur = data;
        for (const k of keyPath.split(".")) {
            if (cur === null || typeof cur !== "object" || !(k in cur))
                return fallback;
            cur = cur[k];
        }
        return cur;
    }

    // set("display.mode", "1920x1080@60") — writes the file atomically.
    function set(keyPath, value) {
        setMany([[keyPath, value]]);
    }

    function setMany(pairs) {
        if (!valid) {
            console.error("lounge: refusing to overwrite unparsable " + path);
            return false;
        }
        const d = _clone(data) || {};
        for (const [keyPath, value] of pairs) {
            const keys = keyPath.split(".");
            let cur = d;
            for (let i = 0; i < keys.length - 1; i++) {
                if (cur[keys[i]] === null || typeof cur[keys[i]] !== "object" || Array.isArray(cur[keys[i]]))
                    cur[keys[i]] = {};
                cur = cur[keys[i]];
            }
            if (value === undefined)
                delete cur[keys[keys.length - 1]];
            else
                cur[keys[keys.length - 1]] = value;
        }
        data = d;
        file.setText(JSON.stringify(d, null, 2) + "\n");
        return true;
    }

    FileView {
        id: file
        path: root.path
        watchChanges: true
        atomicWrites: true
        printErrors: false

        onLoaded: root.parse(text())
        onFileChanged: reload()
        onLoadFailed: error => {
            if (error === FileViewError.FileNotFound) {
                root.data = {};
                root.valid = true;
                root.ready = true;
            } else {
                console.error("lounge: cannot read " + root.path + ": " + FileViewError.toString(error));
                root.valid = false;
                root.ready = true;
            }
        }
        onSaveFailed: error => console.error("lounge: cannot write " + root.path + ": " + FileViewError.toString(error))
    }

    // FileView does not create parent directories.
    Process {
        running: true
        command: ["mkdir", "-p", root.path.substring(0, root.path.lastIndexOf("/"))]
    }
}
