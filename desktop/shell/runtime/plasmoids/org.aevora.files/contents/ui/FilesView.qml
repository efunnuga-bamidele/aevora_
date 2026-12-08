// Aevora Files view (reference 04): a places sidebar, a path bar with search, and one glass card that
// shows either the Home overview (Quick Access and Recent Items) or a folder as a grid or a list.
// Copy, move, rename, new folder and trash go through /usr/bin/aevora-files with every path quoted.
// Kept free of plasmoid-only types so it can be rendered on its own for checks. Original Aevora work.
import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import QtCore
import Qt.labs.folderlistmodel
import org.kde.kirigami as Kirigami
import org.kde.plasma.plasma5support as P5Support

Rectangle {
    id: view

    // "" shows the Home overview; otherwise an absolute folder path.
    property string current: ""
    property var history: [""]
    property int historyAt: 0
    property string query: ""
    property bool grid: true
    property string selectedPath: ""
    property bool selectedIsDir: false
    property var clipPaths: []
    property bool clipCut: false
    property var recent: []
    property string prompt: ""          // "" | "rename" | "folder"
    property string message: ""
    property int runs: 0
    // What Aevora Files was opened with (main.qml): a folder path or file:// URL, "select:FILE",
    // "missing:WHAT" (see `aevora-files open`). Read once, when it arrives.
    property var startArgs: []

    readonly property string home: toPath(StandardPaths.writableLocation(StandardPaths.HomeLocation))
    readonly property string trashDir: home + "/.local/share/Trash/files"
    readonly property bool inTrash: current === trashDir
    readonly property var places: [
        { name: tr("Home"), icon: "user-home", path: "" },
        { name: tr("Desktop"), icon: "user-desktop", path: toPath(StandardPaths.writableLocation(StandardPaths.DesktopLocation)) },
        { name: tr("Documents"), icon: "folder-documents", path: toPath(StandardPaths.writableLocation(StandardPaths.DocumentsLocation)) },
        { name: tr("Downloads"), icon: "folder-download", path: toPath(StandardPaths.writableLocation(StandardPaths.DownloadLocation)) },
        { name: tr("Music"), icon: "folder-music", path: toPath(StandardPaths.writableLocation(StandardPaths.MusicLocation)) },
        { name: tr("Pictures"), icon: "folder-pictures", path: toPath(StandardPaths.writableLocation(StandardPaths.PicturesLocation)) },
        { name: tr("Videos"), icon: "folder-videos", path: toPath(StandardPaths.writableLocation(StandardPaths.MoviesLocation)) }
    ]

    Kirigami.Theme.colorSet: Kirigami.Theme.Window
    Kirigami.Theme.inherit: false
    color: Kirigami.Theme.backgroundColor
    focus: true

    // ── helpers ──────────────────────────────────────────────────────────────
    function tr(s) { return (typeof i18n === "function") ? i18n(s) : s; }
    function toPath(u) {
        var s = String(u);
        if (s.indexOf("file://") === 0) s = s.slice(7);
        return decodeURIComponent(s);
    }
    function toUrl(p) { return "file://" + encodeURI(p).replace(/#/g, "%23").replace(/\?/g, "%3F"); }
    function baseName(p) { var i = p.lastIndexOf("/"); return i < 0 ? p : p.slice(i + 1); }
    function parentOf(p) { var i = p.lastIndexOf("/"); return i <= 0 ? "/" : p.slice(0, i); }
    // Single-quote a value for the shell: the only way any path reaches a command line.
    function sq(s) { return "'" + String(s).replace(/'/g, "'\\''") + "'"; }
    function titleOf(p) {
        if (p === "") return tr("Home");
        if (p === trashDir) return tr("Trash");
        if (p === home) return tr("Home folder");
        for (var i = 1; i < places.length; i++) if (places[i].path === p) return places[i].name;
        return baseName(p) || "/";
    }
    function iconFor(name, isDir, path) {
        if (isDir) {
            for (var i = 1; i < places.length; i++) if (places[i].path === path) return places[i].icon;
            return "folder";
        }
        var ext = name.lastIndexOf(".") > 0 ? name.slice(name.lastIndexOf(".") + 1).toLowerCase() : "";
        var map = {
            png: "image-x-generic", jpg: "image-x-generic", jpeg: "image-x-generic", gif: "image-x-generic", webp: "image-x-generic", svg: "image-svg+xml",
            pdf: "application-pdf", txt: "text-x-generic", md: "text-markdown", csv: "text-csv",
            doc: "x-office-document", docx: "x-office-document", odt: "x-office-document",
            xls: "x-office-spreadsheet", xlsx: "x-office-spreadsheet", ods: "x-office-spreadsheet",
            ppt: "x-office-presentation", pptx: "x-office-presentation", odp: "x-office-presentation",
            mp3: "audio-x-generic", flac: "audio-x-generic", wav: "audio-x-generic", ogg: "audio-x-generic",
            mp4: "video-x-generic", mkv: "video-x-generic", webm: "video-x-generic", mov: "video-x-generic",
            zip: "package-x-generic", gz: "package-x-generic", xz: "package-x-generic", tar: "package-x-generic", "7z": "package-x-generic",
            sh: "text-x-script", py: "text-x-python", js: "text-x-javascript", qml: "text-x-qml", html: "text-html", json: "application-json",
            exe: "application-x-ms-dos-executable", msi: "application-x-msi", deb: "application-vnd.debian.binary-package",
            rpm: "application-x-rpm", apk: "application-vnd.android.package-archive", flatpak: "application-vnd.flatpak", appimage: "application-x-executable"
        };
        return map[ext] || "text-x-generic";
    }
    function isImage(name) { return /\.(png|jpe?g|gif|webp)$/i.test(name); }

    function run(command) {
        runs += 1;
        shell.connectSource(command + " #" + runs);   // a unique source name per request
    }
    function go(path) {
        if (path === current) return;
        history = history.slice(0, historyAt + 1).concat([path]);
        historyAt = history.length - 1;
        show(path);
    }
    function show(path) {
        current = path;
        query = "";
        selectedPath = "";
        prompt = "";
        if (path === "") refreshRecent();
    }
    function back() { if (historyAt > 0) { historyAt -= 1; show(history[historyAt]); } }
    function forward() { if (historyAt < history.length - 1) { historyAt += 1; show(history[historyAt]); } }
    function up() { if (current !== "" && current !== "/") go(current === home ? "" : parentOf(current)); }
    function open(path, isDir) {
        if (isDir) go(path); else Qt.openUrlExternally(toUrl(path));
    }
    function refreshRecent() { run("aevora-files recent 8"); }
    // Start at the folder Aevora Files was opened with, as the first page of the history.
    function openStart(args) {
        var folder = "", select = "", missing = "";
        for (var i = 0; i < args.length; i++) {
            var a = String(args[i]);
            if (a.indexOf("select:") === 0) select = a.slice(7);
            else if (a.indexOf("missing:") === 0) missing = a.slice(8);
            else if (a.indexOf("file:") === 0) folder = toPath(a);
            else if (a.charAt(0) === "/") folder = a;
        }
        if (folder.length > 1 && folder.charAt(folder.length - 1) === "/") folder = folder.slice(0, -1);
        if (folder === "" && missing === "") return;
        history = [folder];
        historyAt = 0;
        show(folder);
        if (select !== "" && parentOf(select) === folder) { selectedPath = select; selectedIsDir = false; }
        if (missing !== "") message = tr("Couldn't open %1, showing Home instead.").replace("%1", missing);
    }
    onStartArgsChanged: openStart(startArgs)
    function copySelected(cut) {
        if (selectedPath === "") return;
        clipPaths = [selectedPath];
        clipCut = cut;
        message = (cut ? tr("Ready to move: ") : tr("Copied: ")) + baseName(selectedPath);
    }
    function paste() {
        if (clipPaths.length === 0 || current === "" || inTrash) return;
        var args = clipPaths.map(sq).join(" ");
        run("aevora-files " + (clipCut ? "move " : "copy ") + sq(current) + " " + args);
        if (clipCut) clipPaths = [];
    }
    function trashSelected() {
        if (selectedPath === "" || inTrash) return;
        run("aevora-files trash " + sq(selectedPath));
        selectedPath = "";
    }
    function submitPrompt(text) {
        var name = text.trim();
        if (name === "" || name.indexOf("/") >= 0 || name === "." || name === "..") { message = tr("That name can't be used."); return; }
        if (prompt === "rename" && selectedPath !== "") run("aevora-files rename " + sq(selectedPath) + " " + sq(name));
        else if (prompt === "folder" && current !== "") run("aevora-files mkdir " + sq(current) + " " + sq(name));
        prompt = "";
    }

    P5Support.DataSource {
        id: shell
        engine: "executable"
        onNewData: (source, data) => {
            const out = data["stdout"] || "";
            const err = (data["stderr"] || "").trim();
            if (source.indexOf("aevora-files recent") === 0) {
                const items = [];
                out.split("\n").forEach(line => {
                    const tab = line.indexOf("\t");
                    if (tab > 0) items.push({ path: line.slice(0, tab), when: line.slice(tab + 1) });
                });
                view.recent = items;
            } else if (data["exit code"] !== 0 && err !== "") {
                view.message = err;
            }
            disconnectSource(source);
        }
    }

    Component.onCompleted: { refreshRecent(); openStart(startArgs); }

    Keys.onPressed: event => {
        if (prompt !== "") return;
        const ctrl = event.modifiers & Qt.ControlModifier;
        if (event.key === Qt.Key_Backspace || (event.key === Qt.Key_Left && (event.modifiers & Qt.AltModifier))) { back(); event.accepted = true; }
        else if (event.key === Qt.Key_Right && (event.modifiers & Qt.AltModifier)) { forward(); event.accepted = true; }
        else if (event.key === Qt.Key_Up && (event.modifiers & Qt.AltModifier)) { up(); event.accepted = true; }
        else if (event.key === Qt.Key_Delete) { trashSelected(); event.accepted = true; }
        else if (event.key === Qt.Key_F2 && selectedPath !== "") { prompt = "rename"; event.accepted = true; }
        else if (event.key === Qt.Key_Return && selectedPath !== "") { open(selectedPath, selectedIsDir); event.accepted = true; }
        else if (ctrl && event.key === Qt.Key_C) { copySelected(false); event.accepted = true; }
        else if (ctrl && event.key === Qt.Key_X) { copySelected(true); event.accepted = true; }
        else if (ctrl && event.key === Qt.Key_V) { paste(); event.accepted = true; }
        else if (ctrl && event.key === Qt.Key_F) { search.forceActiveFocus(); event.accepted = true; }
    }

    FolderListModel {
        id: folder
        folder: view.current === "" ? "" : view.toUrl(view.current)
        showDirsFirst: true
        showDotAndDotDot: false
        showHidden: false
        caseSensitive: false
        nameFilters: view.query === "" ? ["*"] : ["*" + view.query + "*"]
        sortField: FolderListModel.Name
    }

    RowLayout {
        anchors.fill: parent
        spacing: 0

        // ── Places ───────────────────────────────────────────────────────────
        Rectangle {
            Layout.fillHeight: true
            Layout.preferredWidth: Kirigami.Units.gridUnit * 12
            color: Qt.alpha(Kirigami.Theme.textColor, 0.035)

            ColumnLayout {
                anchors.fill: parent
                anchors.margins: Kirigami.Units.largeSpacing
                spacing: 2

                RowLayout {
                    Layout.bottomMargin: Kirigami.Units.largeSpacing
                    Kirigami.Icon { source: "system-file-manager"; implicitWidth: Kirigami.Units.iconSizes.smallMedium; implicitHeight: implicitWidth }
                    QQC2.Label { text: view.tr("Files"); font.weight: Font.DemiBold; font.pixelSize: 15 }
                }
                Repeater {
                    model: view.places
                    delegate: PlaceRow {
                        required property var modelData
                        Layout.fillWidth: true
                        label: modelData.name
                        iconName: modelData.icon
                        active: view.current === modelData.path
                        onClicked: view.go(modelData.path)
                    }
                }
                Rectangle { Layout.fillWidth: true; Layout.topMargin: 6; Layout.bottomMargin: 6; height: 1; color: Qt.alpha(Kirigami.Theme.textColor, 0.10) }
                PlaceRow {
                    Layout.fillWidth: true
                    label: view.tr("Home folder")
                    iconName: "folder-home"
                    active: view.current === view.home
                    onClicked: view.go(view.home)
                }
                PlaceRow {
                    Layout.fillWidth: true
                    label: view.tr("Trash")
                    iconName: "user-trash"
                    active: view.inTrash
                    onClicked: view.go(view.trashDir)
                }
                Item { Layout.fillHeight: true }
            }
        }

        // ── Path bar and content card ───────────────────────────────────────
        ColumnLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.margins: Kirigami.Units.largeSpacing
            spacing: Kirigami.Units.largeSpacing

            RowLayout {
                Layout.fillWidth: true
                spacing: 4
                QQC2.ToolButton { icon.name: "go-previous"; enabled: view.historyAt > 0; onClicked: view.back(); QQC2.ToolTip.text: view.tr("Back"); QQC2.ToolTip.visible: hovered }
                QQC2.ToolButton { icon.name: "go-next"; enabled: view.historyAt < view.history.length - 1; onClicked: view.forward(); QQC2.ToolTip.text: view.tr("Forward"); QQC2.ToolTip.visible: hovered }
                QQC2.ToolButton { icon.name: "go-up"; enabled: view.current !== ""; onClicked: view.up(); QQC2.ToolTip.text: view.tr("Up one level"); QQC2.ToolTip.visible: hovered }

                // Breadcrumb: Home › Documents › Project
                Rectangle {
                    Layout.fillWidth: true
                    Layout.minimumWidth: Kirigami.Units.gridUnit * 10
                    implicitHeight: Kirigami.Units.gridUnit * 1.8
                    radius: height / 2
                    color: Qt.alpha(Kirigami.Theme.textColor, 0.05)
                    Flickable {
                        anchors.fill: parent
                        anchors.leftMargin: Kirigami.Units.largeSpacing
                        anchors.rightMargin: Kirigami.Units.largeSpacing
                        contentWidth: crumbs.implicitWidth
                        onContentWidthChanged: contentX = Math.max(0, contentWidth - width)
                        onWidthChanged: contentX = Math.max(0, contentWidth - width)
                        clip: true
                        interactive: contentWidth > width
                        Row {
                            id: crumbs
                            height: parent.height
                            spacing: 2
                            Repeater {
                                model: {
                                    var out = [{ name: view.tr("Home"), path: "" }];
                                    if (view.current === "" ) return out;
                                    if (view.current === view.trashDir) return out.concat([{ name: view.tr("Trash"), path: view.trashDir }]);
                                    var base = view.current.indexOf(view.home) === 0 ? view.home : "";
                                    var rest = view.current.slice(base.length).split("/").filter(s => s !== "");
                                    var acc = base;
                                    if (base === "") out = [{ name: "/", path: "/" }];
                                    for (var i = 0; i < rest.length; i++) { acc += "/" + rest[i]; out.push({ name: rest[i], path: acc }); }
                                    return out;
                                }
                                delegate: Row {
                                    required property var modelData
                                    required property int index
                                    anchors.verticalCenter: parent ? parent.verticalCenter : undefined
                                    spacing: 2
                                    QQC2.Label { text: "›"; opacity: 0.5; visible: index > 0; anchors.verticalCenter: parent.verticalCenter }
                                    QQC2.Label {
                                        text: modelData.name
                                        anchors.verticalCenter: parent.verticalCenter
                                        font.weight: modelData.path === view.current ? Font.DemiBold : Font.Normal
                                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: view.go(modelData.path) }
                                    }
                                }
                            }
                        }
                    }
                }

                QQC2.TextField {
                    id: search
                    Layout.fillWidth: true
                    Layout.minimumWidth: Kirigami.Units.gridUnit * 6
                    Layout.maximumWidth: Kirigami.Units.gridUnit * 13
                    placeholderText: view.current === "" ? view.tr("Search Home folder") : view.tr("Search this folder")
                    text: view.query
                    onTextEdited: {
                        if (view.current === "" && text !== "") view.go(view.home);
                        view.query = text;
                    }
                }
            }

            // The glass card.
            Rectangle {
                Layout.fillWidth: true
                Layout.fillHeight: true
                radius: Kirigami.Units.gridUnit
                color: Qt.alpha(Kirigami.Theme.textColor, 0.03)
                border.width: 1
                border.color: Qt.alpha(Kirigami.Theme.textColor, 0.08)

                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: Kirigami.Units.largeSpacing * 1.5
                    spacing: Kirigami.Units.largeSpacing

                    // Title and actions
                    RowLayout {
                        Layout.fillWidth: true
                        QQC2.Label {
                            Layout.fillWidth: true
                            text: view.titleOf(view.current)
                            font.pixelSize: 24
                            font.weight: Font.DemiBold
                            elide: Text.ElideRight
                        }
                        Row {
                            visible: view.current !== "" && !view.inTrash
                            spacing: 2
                            QQC2.ToolButton { icon.name: "folder-new"; onClicked: view.prompt = "folder"; QQC2.ToolTip.text: view.tr("New folder"); QQC2.ToolTip.visible: hovered }
                            QQC2.ToolButton { icon.name: "edit-cut"; enabled: view.selectedPath !== ""; onClicked: view.copySelected(true); QQC2.ToolTip.text: view.tr("Cut"); QQC2.ToolTip.visible: hovered }
                            QQC2.ToolButton { icon.name: "edit-copy"; enabled: view.selectedPath !== ""; onClicked: view.copySelected(false); QQC2.ToolTip.text: view.tr("Copy"); QQC2.ToolTip.visible: hovered }
                            QQC2.ToolButton { icon.name: "edit-paste"; enabled: view.clipPaths.length > 0; onClicked: view.paste(); QQC2.ToolTip.text: view.tr("Paste"); QQC2.ToolTip.visible: hovered }
                            QQC2.ToolButton { icon.name: "edit-rename"; enabled: view.selectedPath !== ""; onClicked: view.prompt = "rename"; QQC2.ToolTip.text: view.tr("Rename"); QQC2.ToolTip.visible: hovered }
                            QQC2.ToolButton { icon.name: "user-trash"; enabled: view.selectedPath !== ""; onClicked: view.trashSelected(); QQC2.ToolTip.text: view.tr("Move to Trash"); QQC2.ToolTip.visible: hovered }
                            QQC2.ToolButton {
                                icon.name: view.grid ? "view-list-details" : "view-list-icons"
                                onClicked: view.grid = !view.grid
                                QQC2.ToolTip.text: view.grid ? view.tr("Show as list") : view.tr("Show as grid"); QQC2.ToolTip.visible: hovered
                            }
                        }
                        QQC2.Button {
                            visible: view.inTrash && folder.count > 0
                            text: view.tr("Empty Trash")
                            icon.name: "trash-empty"
                            onClicked: view.run("aevora-files empty-trash")
                        }
                    }

                    // Name prompt (new folder / rename)
                    RowLayout {
                        Layout.fillWidth: true
                        visible: view.prompt !== ""
                        QQC2.Label { text: view.prompt === "rename" ? view.tr("New name:") : view.tr("Folder name:") }
                        QQC2.TextField {
                            id: promptField
                            Layout.fillWidth: true
                            onVisibleChanged: if (visible) {
                                text = view.prompt === "rename" ? view.baseName(view.selectedPath) : view.tr("New folder");
                                forceActiveFocus(); selectAll();
                            }
                            onAccepted: view.submitPrompt(text)
                            Keys.onEscapePressed: view.prompt = ""
                        }
                        QQC2.Button { text: view.prompt === "rename" ? view.tr("Rename") : view.tr("Create"); highlighted: true; onClicked: view.submitPrompt(promptField.text) }
                        QQC2.Button { text: view.tr("Cancel"); onClicked: view.prompt = "" }
                    }

                    // Message line (errors, copy notes)
                    QQC2.Label {
                        Layout.fillWidth: true
                        visible: view.message !== ""
                        text: view.message
                        color: Kirigami.Theme.neutralTextColor
                        wrapMode: Text.Wrap
                        Timer { running: view.message !== ""; interval: 5000; onTriggered: view.message = "" }
                    }

                    // ── Home overview ───────────────────────────────────────
                    ColumnLayout {
                        visible: view.current === ""
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        spacing: Kirigami.Units.largeSpacing

                        Section {
                            Layout.fillWidth: true
                            title: view.tr("Quick Access")
                            iconName: "starred-symbolic"
                            GridLayout {
                                width: parent.width
                                columns: Math.max(3, Math.floor(width / (Kirigami.Units.gridUnit * 7)))
                                rowSpacing: Kirigami.Units.smallSpacing
                                columnSpacing: Kirigami.Units.smallSpacing
                                Repeater {
                                    model: view.places.slice(1)
                                    delegate: QuickTile {
                                        required property var modelData
                                        Layout.fillWidth: true
                                        label: modelData.name
                                        iconName: modelData.icon
                                        path: modelData.path
                                        onClicked: view.go(modelData.path)
                                    }
                                }
                            }
                        }

                        Section {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            title: view.tr("Recent Items")
                            iconName: "document-open-recent-symbolic"
                            Column {
                                width: parent.width
                                spacing: 2
                                QQC2.Label {
                                    visible: view.recent.length === 0
                                    text: view.tr("Files you open will appear here.")
                                    opacity: 0.6
                                }
                                Repeater {
                                    model: view.recent
                                    delegate: ItemRow {
                                        required property var modelData
                                        width: parent.width
                                        name: view.baseName(modelData.path)
                                        detail: view.titleOf(view.parentOf(modelData.path))
                                        when: modelData.when
                                        iconName: view.iconFor(view.baseName(modelData.path), false, modelData.path)
                                        onActivated: view.open(modelData.path, false)
                                    }
                                }
                            }
                        }
                    }

                    // ── Folder contents ─────────────────────────────────────
                    Item {
                        visible: view.current !== ""
                        Layout.fillWidth: true
                        Layout.fillHeight: true

                        QQC2.Label {
                            anchors.centerIn: parent
                            visible: folder.status === FolderListModel.Ready && folder.count === 0
                            text: view.query !== "" ? view.tr("Nothing matches “%1”").replace("%1", view.query)
                                : view.inTrash ? view.tr("Trash is empty") : view.tr("This folder is empty")
                            opacity: 0.6
                        }

                        GridView {
                            id: gridView
                            anchors.fill: parent
                            visible: view.grid
                            clip: true
                            model: folder
                            cellWidth: Kirigami.Units.gridUnit * 7
                            cellHeight: Kirigami.Units.gridUnit * 7
                            QQC2.ScrollBar.vertical: QQC2.ScrollBar {}
                            delegate: Item {
                                required property string fileName
                                required property string filePath
                                required property bool fileIsDir
                                width: gridView.cellWidth
                                height: gridView.cellHeight
                                Rectangle {
                                    anchors.fill: parent
                                    anchors.margins: 3
                                    radius: Kirigami.Units.gridUnit * 0.6
                                    color: view.selectedPath === filePath ? Qt.alpha(Kirigami.Theme.highlightColor, 0.22)
                                         : cellMouse.containsMouse ? Qt.alpha(Kirigami.Theme.textColor, 0.06) : "transparent"
                                    Column {
                                        anchors.centerIn: parent
                                        width: parent.width - 8
                                        spacing: 4
                                        Item {
                                            width: Kirigami.Units.iconSizes.huge
                                            height: width
                                            anchors.horizontalCenter: parent.horizontalCenter
                                            Kirigami.Icon {
                                                anchors.fill: parent
                                                visible: !thumb.visible
                                                source: view.iconFor(fileName, fileIsDir, filePath)
                                            }
                                            Image {
                                                id: thumb
                                                anchors.fill: parent
                                                visible: status === Image.Ready
                                                source: (!fileIsDir && view.isImage(fileName)) ? view.toUrl(filePath) : ""
                                                sourceSize.width: 128
                                                sourceSize.height: 128
                                                asynchronous: true
                                                fillMode: Image.PreserveAspectCrop
                                            }
                                        }
                                        QQC2.Label {
                                            width: parent.width
                                            text: fileName
                                            horizontalAlignment: Text.AlignHCenter
                                            elide: Text.ElideMiddle
                                            maximumLineCount: 2
                                            wrapMode: Text.WrapAnywhere
                                            font.pixelSize: 12
                                        }
                                    }
                                }
                                MouseArea {
                                    id: cellMouse
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    onClicked: { view.selectedPath = filePath; view.selectedIsDir = fileIsDir; view.forceActiveFocus(); }
                                    onDoubleClicked: view.open(filePath, fileIsDir)
                                }
                            }
                        }

                        ListView {
                            id: listView
                            anchors.fill: parent
                            visible: !view.grid
                            clip: true
                            model: folder
                            QQC2.ScrollBar.vertical: QQC2.ScrollBar {}
                            delegate: ItemRow {
                                required property string fileName
                                required property string filePath
                                required property bool fileIsDir
                                required property var fileModified
                                required property var fileSize
                                width: listView.width
                                name: fileName
                                detail: fileIsDir ? view.tr("Folder") : Math.max(1, Math.round(fileSize / 1024)) + " KB"
                                when: Qt.formatDate(fileModified, "d MMM yyyy")
                                iconName: view.iconFor(fileName, fileIsDir, filePath)
                                selected: view.selectedPath === filePath
                                onPicked: { view.selectedPath = filePath; view.selectedIsDir = fileIsDir; view.forceActiveFocus(); }
                                onActivated: view.open(filePath, fileIsDir)
                            }
                        }
                    }

                    QQC2.Label {
                        Layout.alignment: Qt.AlignHCenter
                        visible: view.current !== ""
                        text: folder.count === 1 ? view.tr("1 item") : view.tr("%1 items").replace("%1", folder.count)
                        opacity: 0.6
                        font.pixelSize: 12
                    }
                }
            }
        }
    }

    // ── small components ─────────────────────────────────────────────────────
    component PlaceRow: Rectangle {
        id: place
        property string label
        property string iconName
        property bool active: false
        signal clicked()
        implicitHeight: Kirigami.Units.gridUnit * 1.9
        radius: Kirigami.Units.gridUnit * 0.5
        color: active ? Qt.alpha(Kirigami.Theme.highlightColor, 0.18)
             : placeMouse.containsMouse ? Qt.alpha(Kirigami.Theme.textColor, 0.06) : "transparent"
        Rectangle { visible: place.active; width: 3; height: parent.height * 0.5; radius: 2; anchors.verticalCenter: parent.verticalCenter; color: Kirigami.Theme.highlightColor }
        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: Kirigami.Units.largeSpacing
            anchors.rightMargin: Kirigami.Units.largeSpacing
            spacing: Kirigami.Units.largeSpacing
            Kirigami.Icon { source: place.iconName; implicitWidth: Kirigami.Units.iconSizes.small; implicitHeight: implicitWidth }
            QQC2.Label { Layout.fillWidth: true; text: place.label; elide: Text.ElideRight; font.weight: place.active ? Font.DemiBold : Font.Normal }
        }
        MouseArea { id: placeMouse; anchors.fill: parent; hoverEnabled: true; onClicked: place.clicked() }
    }

    component Section: Rectangle {
        id: section
        property string title
        property string iconName
        default property alias content: holder.data
        readonly property real pad: Kirigami.Units.largeSpacing * 1.5
        implicitHeight: head.implicitHeight + holder.childrenRect.height + pad * 3
        radius: Kirigami.Units.gridUnit * 0.8
        color: Qt.alpha(Kirigami.Theme.backgroundColor, 0.7)
        border.width: 1
        border.color: Qt.alpha(Kirigami.Theme.textColor, 0.07)
        RowLayout {
            id: head
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: section.pad }
            Kirigami.Icon { source: section.iconName; implicitWidth: Kirigami.Units.iconSizes.small; implicitHeight: implicitWidth }
            QQC2.Label { text: section.title; font.weight: Font.DemiBold }
            Item { Layout.fillWidth: true }
        }
        Item {
            id: holder
            anchors { left: parent.left; right: parent.right; top: head.bottom; bottom: parent.bottom; margins: section.pad }
        }
    }

    component QuickTile: Rectangle {
        id: tile
        property string label
        property string iconName
        property string path
        signal clicked()
        implicitHeight: Kirigami.Units.gridUnit * 6
        radius: Kirigami.Units.gridUnit * 0.6
        color: tileMouse.containsMouse ? Qt.alpha(Kirigami.Theme.textColor, 0.06) : "transparent"
        FolderListModel { id: counter; folder: view.toUrl(tile.path); showHidden: false; showDotAndDotDot: false }
        Column {
            anchors.centerIn: parent
            spacing: 2
            Kirigami.Icon { source: tile.iconName; width: Kirigami.Units.iconSizes.large; height: width; anchors.horizontalCenter: parent.horizontalCenter }
            QQC2.Label { text: tile.label; font.weight: Font.DemiBold; anchors.horizontalCenter: parent.horizontalCenter }
            QQC2.Label {
                text: counter.count === 1 ? view.tr("1 item") : view.tr("%1 items").replace("%1", counter.count)
                opacity: 0.6; font.pixelSize: 11; anchors.horizontalCenter: parent.horizontalCenter
            }
        }
        MouseArea { id: tileMouse; anchors.fill: parent; hoverEnabled: true; onClicked: tile.clicked() }
    }

    component ItemRow: Rectangle {
        id: row
        property string name
        property string detail
        property string when
        property string iconName
        property bool selected: false
        signal picked()
        signal activated()
        implicitHeight: Kirigami.Units.gridUnit * 2.2
        radius: Kirigami.Units.gridUnit * 0.4
        color: selected ? Qt.alpha(Kirigami.Theme.highlightColor, 0.22)
             : rowMouse.containsMouse ? Qt.alpha(Kirigami.Theme.textColor, 0.05) : "transparent"
        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: Kirigami.Units.largeSpacing
            anchors.rightMargin: Kirigami.Units.largeSpacing
            spacing: Kirigami.Units.largeSpacing
            Kirigami.Icon { source: row.iconName; implicitWidth: Kirigami.Units.iconSizes.smallMedium; implicitHeight: implicitWidth }
            QQC2.Label { Layout.fillWidth: true; text: row.name; elide: Text.ElideMiddle }
            QQC2.Label { text: row.when; opacity: 0.6; font.pixelSize: 12 }
            QQC2.Label { Layout.preferredWidth: Kirigami.Units.gridUnit * 8; text: row.detail; opacity: 0.6; font.pixelSize: 12; elide: Text.ElideRight; horizontalAlignment: Text.AlignRight }
        }
        MouseArea {
            id: rowMouse
            anchors.fill: parent
            hoverEnabled: true
            onClicked: row.picked()
            onDoubleClicked: row.activated()
        }
    }
}
