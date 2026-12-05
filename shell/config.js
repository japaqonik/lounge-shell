.pragma library
// Lounge Shell default configuration.
//
// Every value can be overridden in ~/.config/lounge/settings.json (objects are
// deep-merged, arrays are replaced). "~", "$HOME" and "$USER" are expanded in
// paths and commands. No shell is involved: commands are argument vectors.

// Large tiles on the main menu. A tile either opens a launcher view
// ("view": "files") or starts an application ("cmd" + optional "args").
// For the browser, the start page from settings is appended unless "args" is set.
var apps = [
    {
        id: "browser",
        label: "Browser",
        icon: "globe",
        // A normal maximized window with tabs; use "--kiosk" instead of
        // "--start-maximized" for a single full-screen page.
        // lounge-chromium marks the last exit as clean (no "Restore" bubble).
        cmd: ["lounge-chromium", "--start-maximized", "--ozone-platform=wayland",
              "--user-data-dir=$HOME/.config/lounge/chromium",
              "--no-first-run", "--disable-session-crashed-bubble",
              "--noerrdialogs", "--password-store=basic",
              // Dark browser UI; pages that support a dark theme use it too.
              "--force-dark-mode",
              // {uiScale} is replaced with browser.uiScale.
              "--force-device-scale-factor={uiScale}"],
        useStartUrl: true
    },
    { id: "files", label: "Files", icon: "folder", view: "files" }
    // Example of another tile:
    // { id: "youtube", label: "YouTube", icon: "youtube",
    //   cmd: ["lounge-chromium", "--kiosk", "--ozone-platform=wayland",
    //         "--user-data-dir=$HOME/.config/lounge/chromium-yt"],
    //   args: ["https://www.youtube.com"] }
];

var video = {
    extensions: ["mkv", "mp4", "avi", "mov", "webm", "m4v", "ts", "mpg", "mpeg", "wmv"],
    startDir: "~/Videos",
    showHidden: false,
    mountRoots: ["/media/$USER", "/run/media/$USER"],
    player: ["vlc", "--fullscreen", "--play-and-exit", "--no-video-title-show",
             "--no-qt-privacy-ask"]
};

var browser = {
    // Browser UI and pages relative to the display scale: 2 = twice as big as
    // the launcher's scale (readable from the couch). Measured on the Pi 5 with
    // Chromium on Wayland: the factor multiplies the output scale; above 3 it
    // stops growing.
    uiScale: 2,
    // Page opened on every start, in addition to whatever Chromium restores.
    // "" = none: Chromium's own "On startup" setting decides (e.g. restore the
    // previous tabs). youtube.com/tv only works with a TV user agent.
    startUrl: "",
    startPages: [
        { label: "None (browser's own startup setting)", url: "" },
        { label: "YouTube", url: "https://www.youtube.com" },
        { label: "DuckDuckGo", url: "https://duckduckgo.com" },
        { label: "Google", url: "https://www.google.com" },
        { label: "Wikipedia", url: "https://www.wikipedia.org" }
    ]
};

// Qt key names (Qt.Key_<name>). XF86 aliases such as "XF86Back",
// "XF86HomePage" and "BackSpace" are accepted too. Mouse buttons can be
// mapped as well: MouseLeft, MouseRight, MouseMiddle, MouseBack, MouseForward.
// A mapped click acts on the highlighted item, wherever the pointer is.
var keys = {
    up: ["Up"],
    down: ["Down"],
    left: ["Left"],
    right: ["Right"],
    accept: ["Return", "Enter", "Space", "MouseLeft"],
    back: ["Escape", "Backspace", "Back", "MouseRight"],
    pageUp: ["PageUp"],
    pageDown: ["PageDown"],
    home: ["HomePage"]
};

var input = {
    debounceMs: 300,         // ignore Enter this long after an app exits
    closeGraceMs: 5000       // Home: wait this long for the app window to close before SIGTERM
};

var ui = {
    clock: true,
    clock24h: true,
    layout: "row",           // "row" or "grid"
    gridColumns: 4,
    background: "",          // image path, empty = solid color
    fullscreen: false        // labwc maximizes the window; true = request fullscreen
};

var theme = {
    accent: "#4fc3f7",
    accents: [
        { label: "Sky", color: "#4fc3f7" },
        { label: "Mint", color: "#4dd0a1" },
        { label: "Amber", color: "#ffb74d" },
        { label: "Coral", color: "#ff7a6b" },
        { label: "Violet", color: "#b39ddb" },
        { label: "White", color: "#eceff1" }
    ],
    fontScale: 1.0,
    fontScales: [
        { label: "Small", value: 0.85 },
        { label: "Medium", value: 1.0 },
        { label: "Large", value: 1.2 }
    ],
    background: "#101418",
    surface: "#1c232b",
    surfaceHigh: "#27313b",
    text: "#f2f5f7",
    textDim: "#93a1ad",
    danger: "#ef5350",
    fontFamily: "sans-serif",
    monoFamily: "monospace"
};

var display = {
    mode: "3840x2160@30",
    scale: 2,
    confirmSeconds: 15,
    // Used when `lounge-apply-display --list` is unavailable.
    modes: ["3840x2160@60", "3840x2160@30", "2560x1440@60", "1920x1080@60"],
    scales: [1, 1.25, 1.5, 2]
};

var power = {
    reboot: ["systemctl", "reboot"],
    poweroff: ["systemctl", "poweroff"]
};

var dev = {
    fakeApps: false          // enables the "fake" app id (sleep <arg>) for tests
};
