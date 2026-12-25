pragma Singleton
import QtQuick
import Quickshell
import "config.js" as Defaults

// Effective configuration: config.js defaults deep-merged with settings.json,
// plus dev-mode overrides. All properties update live when settings change.
Singleton {
    id: root

    readonly property bool devMode: Quickshell.env("LOUNGE_DEV") === "1"
    readonly property string home: Quickshell.env("HOME") || "/"
    readonly property string user: Quickshell.env("USER") || home.substring(home.lastIndexOf("/") + 1)

    readonly property var merged: build(Settings.data)

    readonly property var apps: merged.apps
    readonly property var tiles: merged.tiles || []
    readonly property var files: merged.files
    readonly property var browser: merged.browser
    readonly property var terminal: merged.terminal
    readonly property var keys: merged.keys
    readonly property var input: merged.input
    readonly property var ui: merged.ui
    readonly property var theme: merged.theme
    readonly property var display: merged.display
    readonly property var power: merged.power
    readonly property var dev: merged.dev

    function defaults() {
        return {
            apps: Defaults.apps,
            tiles: Defaults.tiles,
            files: Defaults.files,
            browser: Defaults.browser,
            terminal: Defaults.terminal,
            keys: Defaults.keys,
            input: Defaults.input,
            ui: Defaults.ui,
            theme: Defaults.theme,
            display: Defaults.display,
            power: Defaults.power,
            dev: Defaults.dev
        };
    }

    // File type entry for a file name (by extension), or null.
    function fileType(name) {
        const dot = String(name).lastIndexOf(".");
        if (dot <= 0)
            return null;
        const ext = name.substring(dot + 1).toLowerCase();
        const types = (files && files.types) || [];
        for (const t of types)
            if ((t.extensions || []).some(e => String(e).toLowerCase() === ext))
                return t;
        return null;
    }

    function fileTypeById(id) {
        const types = (files && files.types) || [];
        for (const t of types)
            if (t.id === id)
                return t;
        return null;
    }

    function isObject(v) {
        return v !== null && typeof v === "object" && !Array.isArray(v);
    }

    function deepMerge(base, over) {
        if (!isObject(base) || !isObject(over))
            return over === undefined ? base : over;
        const out = {};
        for (const k in base)
            out[k] = base[k];
        for (const k in over)
            out[k] = (k in base) ? deepMerge(base[k], over[k]) : over[k];
        return out;
    }

    // Expands "~", "$HOME" and "$USER" in strings (recursively in arrays/objects).
    function expand(v) {
        if (typeof v === "string") {
            let s = v.replace(/\$HOME|\$\{HOME\}/g, home).replace(/\$USER|\$\{USER\}/g, user);
            if (s === "~" || s.startsWith("~/"))
                s = home + s.substring(1);
            return s;
        }
        if (Array.isArray(v))
            return v.map(expand);
        if (isObject(v)) {
            const out = {};
            for (const k in v)
                out[k] = expand(v[k]);
            return out;
        }
        return v;
    }

    function build(userData) {
        const m = expand(deepMerge(JSON.parse(JSON.stringify(defaults())), userData || {}));
        if (devMode) {
            m.dev.fakeApps = true;
            // Never power off or reboot the development machine.
            m.power = { reboot: ["true"], poweroff: ["true"] };
        }
        // Tiles added in Settings come after the configured apps.
        m.apps = (m.apps || []).concat((m.tiles || []).filter(t => t && t.id && t.cmd));
        return m;
    }
}
