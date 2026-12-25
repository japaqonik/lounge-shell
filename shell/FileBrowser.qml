import QtQuick
import Quickshell
import Quickshell.Io
import qs
import qs.components

// Console-style file browser over the whole file system. Lists folders and
// every file; files are opened with the program configured for their type
// (Config.files.types), other files are shown dimmed and cannot be opened.
// In pick mode only folders plus a "[ Use this folder ]" row are listed.
//
// ".." (and Back) go to the parent folder; Back at "/" leaves the browser
// (in pick mode Back cancels right away). The selection in every visited
// folder is remembered, so going up selects the folder you came from.
Item {
    id: root

    property bool pickMode: false
    property string reloadId: "fileBrowser"
    readonly property string startDir: Config.files.startDir

    readonly property alias currentDir: st.dir
    property var entries: []
    property int dirCount: 0
    property int fileCount: 0
    property string hint: ""
    property bool loading: true

    // Last listing of st.dir: { dir, error, items: [{ t, name }], usb: [path] }.
    property var listing: null
    property bool listPending: false
    property bool fallbackHome: false

    signal exitRequested()
    signal picked(string path)

    PersistentProperties {
        id: st
        reloadableId: root.reloadId
        // Plain strings: arrays and objects do not survive a hot reload
        // (they belong to the old QML engine).
        property string dir: ""
        property string positionsJson: "{}"
        onLoaded: if (dir !== "") root.requestList()
    }

    function positions() {
        try {
            return JSON.parse(st.positionsJson) || {};
        } catch (e) {
            return {};
        }
    }

    // ---- helpers ---------------------------------------------------------
    function prettyPath(p) {
        const home = Config.home;
        let s = p;
        if (s === home)
            s = "~";
        else if (s.startsWith(home + "/"))
            s = "~" + s.substring(home.length);
        return s.split("/").filter(x => x !== "").join("  /  ") || "/";
    }

    function joinPath(dir, name) {
        return dir === "/" ? "/" + name : dir + "/" + name;
    }
    function parentOf(dir) {
        const i = dir.lastIndexOf("/");
        return i <= 0 ? "/" : dir.substring(0, i);
    }
    function baseName(p) {
        return p.substring(p.lastIndexOf("/") + 1);
    }

    // Case-insensitive natural order: "e2" before "e10".
    function naturalCompare(a, b) {
        const re = /(\d+)|(\D+)/g;
        const x = a.toLowerCase().match(re) || [];
        const y = b.toLowerCase().match(re) || [];
        for (let i = 0; i < Math.min(x.length, y.length); i++) {
            if (x[i] === y[i])
                continue;
            if (/^\d/.test(x[i]) && /^\d/.test(y[i])) {
                const d = parseInt(x[i], 10) - parseInt(y[i], 10);
                if (d !== 0)
                    return d;
            }
            return x[i] < y[i] ? -1 : 1;
        }
        if (x.length !== y.length)
            return x.length - y.length;
        return a < b ? -1 : (a > b ? 1 : 0);
    }

    function selected() {
        return entries[list.currentIndex] || null;
    }

    // ---- navigation ------------------------------------------------------
    // Opens the browser: keeps the previous folder if there is one (and
    // re-reads it, the contents may have changed).
    function open() {
        if (st.dir === "")
            start(startDir);
        else
            requestList();
        list.forceLayout();
    }

    // Starts at `dir`; falls back to home if it does not exist.
    function start(dir) {
        fallbackHome = true;
        setDir(dir);
    }

    function setDir(dir) {
        if (st.dir !== "" && list.currentIndex >= 0)
            remember();
        st.dir = dir;
        hint = "";
        loading = true;
        listing = null;
        rebuild();
        requestList();
    }

    function enter(dir) {
        setDir(dir);
    }

    function goUp() {
        if (st.dir === "/") {
            exitRequested();
            return;
        }
        if (list.currentIndex >= 0)
            remember();
        const parent = parentOf(st.dir);
        const p = positions();
        p[parent] = { name: baseName(st.dir), index: -1 };
        st.positionsJson = JSON.stringify(p);
        setDir(parent);
    }

    function goBack() {
        if (pickMode) {
            exitRequested();
            return;
        }
        goUp();
    }

    function remember() {
        const e = entries[list.currentIndex];
        if (!e || loading)
            return;
        const p = positions();
        p[st.dir] = { name: e.name, index: list.currentIndex };
        st.positionsJson = JSON.stringify(p);
    }

    function activate(i) {
        const e = entries[i];
        if (!e)
            return;
        switch (e.kind) {
        case "up":
            goUp();
            break;
        case "pick":
            picked(st.dir);
            break;
        case "dir":
        case "usb":
            list.currentIndex = i;
            enter(e.path);
            break;
        case "file":
            if (!e.openable)
                break;
            list.currentIndex = i;
            remember();
            AppRunner.openFile(e.path);
            break;
        }
    }

    // ---- listing ---------------------------------------------------------
    // One `find` per folder. The first output line echoes the folder, so a
    // late answer for a folder we already left is recognised and dropped.
    // Folders under the mount roots (USB sticks) come as "u<TAB>path" lines.
    readonly property string listScript:
        'd=$1; shift; printf "=%s\\n" "$d"\n'
        + 'if [ ! -d "$d" ]; then echo "!missing"\n'
        + 'elif [ ! -r "$d" ] || [ ! -x "$d" ]; then echo "!denied"\n'
        + 'else find "$d" -mindepth 1 -maxdepth 1 -printf "%Y\\t%f\\n" 2>/dev/null; fi\n'
        + 'for m in "$@"; do [ -d "$m" ] && find "$m" -mindepth 1 -maxdepth 1 -type d -printf "u\\t%p\\n" 2>/dev/null; done\n'
        + 'exit 0'

    function requestList() {
        if (st.dir === "")
            return;
        if (lister.running) {
            listPending = true;
            return;
        }
        const roots = st.dir === startDir ? (Config.files.mountRoots || []) : [];
        lister.command = ["sh", "-c", listScript, "lounge-ls", st.dir].concat(roots);
        lister.running = true;
    }

    function listed(text) {
        const lines = text.split("\n");
        const head = lines.shift() || "";
        if (!head.startsWith("=") || head.substring(1) !== st.dir)
            return;                        // answer for a folder we already left
        const out = { dir: st.dir, error: "", items: [], usb: [] };
        for (const l of lines) {
            if (l === "")
                continue;
            if (l === "!missing" || l === "!denied") {
                out.error = l.substring(1);
                continue;
            }
            const tab = l.indexOf("\t");
            if (tab < 0)
                continue;
            const t = l.substring(0, tab);
            const name = l.substring(tab + 1);
            if (t === "u")
                out.usb.push(name);
            else
                out.items.push({ t: t, name: name });
        }
        if (out.error === "missing" && fallbackHome && st.dir !== Config.home) {
            const missing = st.dir;
            fallbackHome = false;
            setDir(Config.home);
            hint = "Start directory not found: " + missing;
            return;
        }
        fallbackHome = false;
        listing = out;
        if (out.error === "missing")
            hint = "Folder not found";
        else if (out.error === "denied")
            hint = "No permission to open this folder";
        rebuild();
    }

    Process {
        id: lister
        stdout: StdioCollector {
            onStreamFinished: root.listed(text)
        }
        onExited: {
            if (root.listPending) {
                root.listPending = false;
                Qt.callLater(root.requestList);
            }
        }
    }

    Connections {
        target: Config
        function onFilesChanged() { root.rebuild(); }
    }

    // ---- model -----------------------------------------------------------
    function rebuild() {
        const out = [];
        if (st.dir !== "/")
            out.push({ kind: "up", name: "..", path: parentOf(st.dir) });
        if (pickMode)
            out.push({ kind: "pick", name: "[ Use this folder ]", path: st.dir });
        const ls = listing && listing.dir === st.dir ? listing : null;
        if (!ls) {
            entries = out;
            return;
        }
        const usb = ls.usb.map(p => ({ kind: "usb", name: baseName(p), path: p }));
        usb.sort((a, b) => naturalCompare(a.name, b.name));
        const showHidden = Config.files.showHidden === true;
        const dirs = [], files = [];
        for (const it of ls.items) {
            if (!showHidden && it.name.startsWith("."))
                continue;
            const path = joinPath(st.dir, it.name);
            if (it.t === "d") {
                dirs.push({ kind: "dir", name: it.name, path: path });
            } else if (!pickMode) {
                const type = Config.fileType(it.name);
                files.push({
                    kind: "file", name: it.name, path: path,
                    type: type ? type.id : "",
                    icon: type && type.icon ? String(type.icon) : "file",
                    openable: !!(type && type.open && type.open.length > 0)
                });
            }
        }
        dirs.sort((a, b) => naturalCompare(a.name, b.name));
        files.sort((a, b) => naturalCompare(a.name, b.name));
        dirCount = dirs.length;
        fileCount = files.length;
        entries = out.concat(usb, dirs, files);
        loading = false;
        restoreSelection();
    }

    function restoreSelection() {
        const pos = positions()[st.dir];
        let idx = -1;
        if (pos) {
            idx = entries.findIndex(e => e.kind !== "up" && e.name === pos.name);
            if (idx < 0 && pos.index >= 0)
                idx = Math.min(pos.index, entries.length - 1);
        }
        if (idx < 0)
            idx = entries.length > 1 && entries[0].kind === "up" ? 1 : 0;
        list.currentIndex = idx;
        list.positionViewAtIndex(idx, ListView.Contain);
    }

    // ---- input -----------------------------------------------------------
    function handleAction(a) {
        const n = entries.length;
        const page = Math.max(1, Math.floor(list.height / Theme.rowHeight) - 1);
        switch (a) {
        case "up":
            if (list.currentIndex > 0) list.currentIndex--;
            return true;
        case "down":
            if (list.currentIndex < n - 1) list.currentIndex++;
            return true;
        case "pageUp":
            list.currentIndex = Math.max(0, list.currentIndex - page);
            return true;
        case "pageDown":
            list.currentIndex = Math.min(n - 1, list.currentIndex + page);
            return true;
        case "accept":
            activate(list.currentIndex);
            return true;
        case "back":
            goBack();
            return true;
        case "left":
        case "right":
            return true;
        }
        return false;
    }

    function stateInfo() {
        const e = selected();
        return {
            dir: st.dir,
            index: list.currentIndex,
            selected: e ? e.name : "",
            kind: e ? e.kind : "",
            type: e && e.type ? e.type : "",
            openable: !!(e && e.openable),
            count: entries.length,
            names: entries.map(x => x.name),
            hint: hint,
            loading: loading
        };
    }

    // ---- layout ----------------------------------------------------------
    Text {
        id: header
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.margins: Theme.margin
        text: (root.pickMode ? "Choose folder:  " : "") + root.prettyPath(st.dir)
        color: Theme.text
        font.family: Theme.monoFamily
        font.pixelSize: Theme.fontLarge
        elide: Text.ElideLeft
    }

    Text {
        id: hintText
        anchors.top: header.bottom
        anchors.left: header.left
        visible: root.hint !== ""
        text: root.hint
        color: Theme.danger
        font.family: Theme.fontFamily
        font.pixelSize: Theme.fontSmall
    }

    Rectangle {
        id: listFrame
        anchors.top: hintText.visible ? hintText.bottom : header.bottom
        anchors.topMargin: Theme.spacing
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: selectedName.top
        anchors.leftMargin: Theme.margin
        anchors.rightMargin: Theme.margin
        anchors.bottomMargin: Theme.spacing
        color: Theme.surface
        radius: Theme.radius

        ListView {
            id: list
            anchors.fill: parent
            anchors.margins: Theme.unit
            clip: true
            model: root.entries
            boundsBehavior: Flickable.StopAtBounds
            highlightMoveDuration: Theme.animMs
            highlightResizeDuration: 0
            highlightRangeMode: ListView.ApplyRange
            preferredHighlightBegin: Theme.rowHeight * 2
            preferredHighlightEnd: height - Theme.rowHeight * 2
            keyNavigationEnabled: false
            onCurrentIndexChanged: if (!root.loading && currentIndex >= 0) root.remember()

            highlight: Rectangle {
                color: Theme.accentSoft
                radius: Theme.radius
                border.width: Theme.border
                border.color: Theme.accent
            }

            delegate: Item {
                id: row
                required property var modelData
                required property int index
                width: ListView.view.width
                height: Theme.rowHeight

                readonly property bool dim: modelData.kind === "up"
                                            || (modelData.kind === "file" && !modelData.openable)
                readonly property string iconName: modelData.kind === "file" ? modelData.icon
                    : (({ up: "up", dir: "folder", usb: "usb", pick: "check" })[modelData.kind] || "file")

                Icon {
                    id: rowIcon
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.left: parent.left
                    anchors.leftMargin: Theme.spacing
                    size: Math.round(Theme.fontNormal * 1.15)
                    name: row.iconName
                    opacity: row.dim ? 0.45 : (row.ListView.isCurrentItem ? 1 : 0.85)
                }

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.left: rowIcon.right
                    anchors.right: parent.right
                    anchors.leftMargin: Math.round(Theme.fontNormal * 0.6)
                    anchors.rightMargin: Theme.spacing
                    text: row.modelData.name
                    elide: Text.ElideMiddle
                    color: row.modelData.kind === "pick" ? Theme.accent
                         : row.dim ? Theme.textDim : Theme.text
                    font.family: Theme.monoFamily
                    font.pixelSize: Theme.fontNormal
                    font.bold: row.ListView.isCurrentItem
                }

                MouseArea {
                    anchors.fill: parent
                    hoverEnabled: true
                    acceptedButtons: Qt.NoButton   // hover only; clicks are mapped in shell.qml
                    id: hoverArea
                    // Only real pointer movement selects (see Pointer.qml).
                    onPositionChanged: mouse => {
                        if (Pointer.moved(hoverArea, mouse.x, mouse.y)) {
                            list.currentIndex = row.index;
                        }
                    }
                }
            }
        }

        Text {
            anchors.centerIn: parent
            visible: !root.loading && root.hint === "" && root.dirCount === 0 && root.fileCount === 0
                     && !root.entries.some(e => e.kind === "usb")
            text: root.pickMode ? "No folders here" : "Empty folder"
            color: Theme.textDim
            font.family: Theme.fontFamily
            font.pixelSize: Theme.fontLarge
        }
    }

    Text {
        id: selectedName
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: footer.top
        anchors.leftMargin: Theme.margin
        anchors.rightMargin: Theme.margin
        anchors.bottomMargin: Theme.unit
        text: {
            const e = root.entries[list.currentIndex];
            if (!e || e.kind === "up")
                return " ";
            if (e.kind === "file" && !e.openable)
                return e.name + "   \u2014   no program set for this file type";
            return e.name;
        }
        color: Theme.text
        wrapMode: Text.WrapAnywhere
        maximumLineCount: 2
        elide: Text.ElideRight
        font.family: Theme.fontFamily
        font.pixelSize: Theme.fontSmall
    }

    Text {
        id: footer
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom
        anchors.margins: Theme.margin
        anchors.topMargin: 0
        text: (root.pickMode
               ? root.dirCount + " folders   ·   Enter: open   ·   [ Use this folder ]: choose   ·   Back: cancel"
               : root.dirCount + " folders, " + root.fileCount + " files   ·   Enter: open   ·   Back: up   ·   Home: menu")
        color: Theme.textDim
        font.family: Theme.fontFamily
        font.pixelSize: Theme.fontSmall
        elide: Text.ElideRight
    }
}
