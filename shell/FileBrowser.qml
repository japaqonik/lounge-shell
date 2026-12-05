import QtQuick
import Quickshell
import Quickshell.Io
import Qt.labs.folderlistmodel
import qs

// Console-style file browser. Lists directories and video files; in pick mode
// only directories plus a "[ Use this folder ]" row.
//
// Navigation uses a history stack: entering a directory pushes the current
// one, Back pops it; with an empty stack Back leaves the browser.
Item {
    id: root

    property bool pickMode: false
    property string reloadId: "fileBrowser"
    readonly property string startDir: Config.video.startDir

    readonly property alias currentDir: st.dir
    property var entries: []
    property int dirCount: 0
    property int fileCount: 0
    property string hint: ""
    property bool loading: true

    signal exitRequested()
    signal picked(string path)

    PersistentProperties {
        id: st
        reloadableId: root.reloadId
        // Kept as JSON strings: arrays and objects do not survive a hot reload
        // (they belong to the old QML engine), plain strings do.
        property string dir: ""
        property string historyJson: "[]"
        property string positionsJson: "{}"
    }

    function parsed(json, fallback) {
        try {
            const v = JSON.parse(json);
            return v === null || v === undefined ? fallback : v;
        } catch (e) {
            return fallback;
        }
    }
    function history() { return parsed(st.historyJson, []); }
    function setHistory(h) { st.historyJson = JSON.stringify(h); }
    function positions() { return parsed(st.positionsJson, {}); }

    // ---- helpers ---------------------------------------------------------
    function toUrl(p) {
        return "file://" + p.split("/").map(encodeURIComponent).join("/");
    }

    function prettyPath(p) {
        const home = Config.home;
        let s = p;
        if (s === home)
            s = "~";
        else if (s.startsWith(home + "/"))
            s = "~" + s.substring(home.length);
        return s.split("/").filter(x => x !== "").join("  /  ") || "/";
    }

    function selected() {
        return entries[list.currentIndex] || null;
    }

    // ---- navigation ------------------------------------------------------
    // Opens the browser: keeps the previous state if there is one.
    function open() {
        if (st.dir === "")
            start(startDir);
        else
            rebuild();
        list.forceLayout();
    }

    // Starts fresh at `dir` (falls back to home if it does not exist).
    function start(dir) {
        setHistory([]);
        hint = "";
        existCheck.target = dir;
        existCheck.command = ["test", "-d", dir];
        existCheck.running = true;
    }

    function setDir(dir) {
        if (st.dir !== "" && list.currentIndex >= 0)
            remember();
        st.dir = dir;
        loading = true;
        if (folderModel.folder.toString() === toUrl(dir) && folderModel.status === FolderListModel.Ready) {
            rebuild();
        } else {
            entries = [{ kind: "up", name: "..", path: "" }];
            folderModel.folder = toUrl(dir);
        }
    }

    function enter(dir) {
        const h = history();
        h.push(st.dir);
        setHistory(h);
        setDir(dir);
    }

    function goBack() {
        const h = history();
        if (h.length === 0) {
            if (list.currentIndex >= 0)
                remember();
            exitRequested();
            return;
        }
        const prev = h.pop();
        setHistory(h);
        setDir(prev);
    }

    function remember() {
        const e = entries[list.currentIndex];
        if (!e)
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
            goBack();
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
            list.currentIndex = i;
            remember();
            AppRunner.launchById("vlc", e.path);
            break;
        }
    }

    // ---- model -----------------------------------------------------------
    function rebuild() {
        if (st.dir === "" || folderModel.status !== FolderListModel.Ready)
            return;
        const out = [{ kind: "up", name: "..", path: "" }];
        if (pickMode)
            out.push({ kind: "pick", name: "[ Use this folder ]", path: st.dir });
        if (st.dir === startDir) {
            for (const m of [usbA, usbB]) {
                if (m.folder.toString() === "" || m.status !== FolderListModel.Ready)
                    continue;
                for (let i = 0; i < m.count; i++)
                    out.push({ kind: "usb", name: m.get(i, "fileName"), path: m.get(i, "filePath") });
            }
        }
        let dirs = 0, files = 0;
        for (let i = 0; i < folderModel.count; i++) {
            const isDir = folderModel.get(i, "fileIsDir");
            if (isDir) {
                dirs++;
                out.push({ kind: "dir", name: folderModel.get(i, "fileName"), path: folderModel.get(i, "filePath") });
            } else if (!pickMode) {
                files++;
                out.push({ kind: "file", name: folderModel.get(i, "fileName"), path: folderModel.get(i, "filePath") });
            }
        }
        dirCount = dirs;
        fileCount = files;
        entries = out;
        loading = false;
        restoreSelection();
    }

    function restoreSelection() {
        const pos = positions()[st.dir];
        let idx = -1;
        if (pos) {
            idx = entries.findIndex(e => e.kind !== "up" && e.name === pos.name);
            if (idx < 0)
                idx = Math.min(pos.index, entries.length - 1);
        }
        if (idx < 0)
            idx = entries.length > 1 ? 1 : 0;
        list.currentIndex = idx;
        list.positionViewAtIndex(idx, ListView.Contain);
    }

    FolderListModel {
        id: folderModel
        showDirsFirst: true
        showDotAndDotDot: false
        showHidden: Config.video.showHidden === true
        showFiles: !root.pickMode
        sortField: FolderListModel.Name
        sortCaseSensitive: false
        caseSensitive: false
        nameFilters: root.pickMode ? [] : (Config.video.extensions || []).map(e => "*." + e)
        onStatusChanged: if (status === FolderListModel.Ready) Qt.callLater(root.rebuild)
        onCountChanged: Qt.callLater(root.rebuild)
    }

    FolderListModel {
        id: usbA
        folder: (Config.video.mountRoots || [])[0] ? root.toUrl(Config.video.mountRoots[0]) : ""
        showFiles: false
        showHidden: false
        sortCaseSensitive: false
        onCountChanged: Qt.callLater(root.rebuild)
    }

    FolderListModel {
        id: usbB
        folder: (Config.video.mountRoots || [])[1] ? root.toUrl(Config.video.mountRoots[1]) : ""
        showFiles: false
        showHidden: false
        sortCaseSensitive: false
        onCountChanged: Qt.callLater(root.rebuild)
    }

    Process {
        id: existCheck
        property string target: ""
        onExited: code => {
            if (code === 0) {
                root.setDir(target);
            } else {
                root.hint = "Start directory not found: " + target;
                root.setDir(Config.home);
            }
        }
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
            depth: history().length,
            index: list.currentIndex,
            selected: e ? e.name : "",
            kind: e ? e.kind : "",
            count: entries.length,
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

                readonly property string tag: ({ up: "   ", dir: "[D]", file: "[V]", usb: "[U]", pick: "[*]" })[modelData.kind] || "   "

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.leftMargin: Theme.spacing
                    anchors.rightMargin: Theme.spacing
                    text: row.tag + "  " + row.modelData.name + (row.modelData.kind === "dir" || row.modelData.kind === "usb" ? "/" : "")
                    elide: Text.ElideMiddle
                    color: row.modelData.kind === "file" ? Theme.text
                         : row.modelData.kind === "pick" ? Theme.accent : Theme.textDim
                    font.family: Theme.monoFamily
                    font.pixelSize: Theme.fontNormal
                    font.bold: row.ListView.isCurrentItem
                }

                MouseArea {
                    anchors.fill: parent
                    hoverEnabled: true
                    acceptedButtons: Qt.NoButton   // hover only; clicks are mapped in shell.qml
                    onEntered: list.currentIndex = row.index
                }
            }
        }

        Text {
            anchors.centerIn: parent
            visible: !root.loading && !root.pickMode && root.dirCount === 0 && root.fileCount === 0
                     && !root.entries.some(e => e.kind === "usb")
            text: "No video files here"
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
        text: { const e = root.entries[list.currentIndex]; return e && e.kind !== "up" ? e.name : " "; }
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
               ? root.dirCount + " folders   ·   Enter: open   ·   [ Use this folder ]: choose   ·   Back: up"
               : root.dirCount + " folders, " + root.fileCount + " videos   ·   Enter: open/play   ·   Back: up   ·   Home: menu")
        color: Theme.textDim
        font.family: Theme.fontFamily
        font.pixelSize: Theme.fontSmall
        elide: Text.ElideRight
    }
}
