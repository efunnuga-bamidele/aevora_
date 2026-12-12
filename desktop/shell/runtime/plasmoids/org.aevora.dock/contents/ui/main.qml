// Aevora Dock (Release five, Dele 6 Dec): the Signature layout's dock, made to feel like macOS.
// Pinned and open apps (one icon per app), magnified under the pointer, pushing neighbours aside;
// an app bounces while it starts and a few times when it asks for attention; a small dot marks
// open apps and the app's name shows above the icon under the pointer. The trash sits at the end.
// Icons are reordered by dragging them along the dock, the others sliding aside (Release seven).
//
// The dock panel is as tall as the largest icon: the strip above the resting dock is the room the
// zoom grows into (Dele accepted that maximised windows stop above it). Plasma would paint the
// panel's own glass over that whole strip, so this widget switches its panel's background off
// (its containment's backgroundHints; Plasma 6.8 Panel.qml then draws no panel frame and
// panelview.cpp turns blur off) and draws its own glass dock at the bottom instead. Only the panel
// holding this widget is affected, and it gets its background back when the widget is removed
// (while it is still alive: libplasma emits destroyedChanged(true) before deleting it).
// Pins are kept in "launchers", in the Icons-only Task Manager's format. Original Aevora work.
import QtQuick
import QtQuick.Layouts
import QtCore
import Qt.labs.folderlistmodel
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.plasma5support as P5Support
import org.kde.plasma.extras as PlasmaExtras
import org.kde.kirigami as Kirigami
import org.kde.ksvg as KSvg
import org.kde.taskmanager as TaskManager
import org.kde.plasma.workspace.dbus as DBus

import "../code/magnify.js" as Magnify
import "../code/dock.js" as Dock
import "../code/reorder.js" as Reorder
// Aevora Stack, installed beside the dock (R21): its folder helpers and pop-up grid.
import "../../../org.aevora.stack/contents/code/stack.js" as Stack

PlasmoidItem {
    id: root

    preferredRepresentation: fullRepresentation
    // Plasma builds the dock's view only once this widget has a size (libplasma
    // AppletQuickItemPrivate::compactRepresentationCheck ignores 0 sizes), and in a panel the widget
    // is sized from this item's own Layout. So the widget asks for room for its icons at rest, as
    // Plasma's own task manager does; once the view exists, its exact Layout takes over (the panel
    // stayed empty on the Chuwi without this, 6 Dec).
    readonly property int restingCount: (Plasmoid.configuration.launchers || []).length
    readonly property var stacks: Plasmoid.configuration.stacks || []
    Layout.minimumWidth: Magnify.length(restingCount + stacks.length + (Plasmoid.configuration.showTrash ? 1 : 0),
                                        (Plasmoid.configuration.showTrash || stacks.length > 0) && restingCount > 0 ? restingCount : -1,
                                        Magnify.options({ iconSize: Plasmoid.configuration.iconSize,
                                                          maxScale: Plasmoid.configuration.maxScale }))
    Layout.preferredWidth: Layout.minimumWidth
    Layout.fillHeight: true
    Plasmoid.backgroundHints: PlasmaCore.Types.NoBackground
    Plasmoid.constraintHints: Plasmoid.CanFillArea

    // Settings page (R8-4, configDock.qml): icon size, magnification and auto-hide change the
    // panels too (the dock's height, the strut panel, hiding), through `aevora-dock apply` and the
    // shell's scripting API: a widget cannot resize or hide its own panel. Not on start-up: the
    // panels were sized when the settings were last applied.
    readonly property string panelSettings: [Plasmoid.configuration.iconSize, Plasmoid.configuration.maxScale,
                                             Plasmoid.configuration.magnification, Plasmoid.configuration.autoHide].join()
    property bool settingsLive: false
    onPanelSettingsChanged: if (settingsLive) applySettings.restart()
    Timer { id: applySettings; interval: 400; onTriggered: dockShell.connectSource("aevora-dock apply") }
    P5Support.DataSource {
        id: dockShell
        engine: "executable"
        onNewData: (source, data) => disconnectSource(source)
    }

    // Kirigami's durations follow System Settings' animation speed; "instant" (longDuration 1 ms,
    // dock.js) means no magnification and no bounce: a starting app shows a faded dot instead.
    readonly property bool reducedMotion: Dock.reducedMotion(Kirigami.Units.longDuration)

    // Apps clicked to start: launcher URL -> time (ms) after which the bounce gives up.
    property var launching: ({})
    readonly property int launchTimeout: 5000

    function launchKey(m) {
        const url = m.LauncherUrlWithoutIcon ? m.LauncherUrlWithoutIcon.toString() : "";
        return url !== "" ? url : String(m.AppId || "");
    }
    function markLaunching(key) {
        if (key === "") return;
        const next = Object.assign({}, launching);
        next[key] = Date.now() + launchTimeout;
        launching = next;
    }
    function stopLaunching(key) {
        if (launching[key] === undefined) return;
        const next = Object.assign({}, launching);
        delete next[key];
        launching = next;
    }
    Timer {
        interval: 250
        repeat: true
        running: Object.keys(root.launching).length > 0
        onTriggered: {
            const now = Date.now(), next = {};
            let changed = false;
            for (const k in root.launching) {
                if (root.launching[k] > now) next[k] = root.launching[k];
                else changed = true;
            }
            if (changed) root.launching = next;
        }
    }

    // Click (dock.js clickAction): start a pinned app; bring an app forward, or minimise it when
    // it is in front. An app with several windows brings all of them forward, as on macOS; once
    // one of them is in front, the next click shows just its windows side by side to pick one
    // (KWin's Window View, as Plasma's task manager does), or brings the next one forward when
    // Window View is off.
    function activate(row, m) {
        const idx = tasksModel.makeModelIndex(row);
        const windows = m.IsGroupParent ? windowsOf(row) : [];
        switch (Dock.clickAction(m, windows, windowView.registered)) {
        case "launch":
            markLaunching(launchKey(m));
            tasksModel.requestActivate(idx);
            break;
        case "minimize":
            tasksModel.requestToggleMinimized(idx);
            break;
        case "raiseAll":
            for (let i = 0; i < windows.length; i++) tasksModel.requestActivate(tasksModel.makeModelIndex(row, i));
            break;
        case "pick":
            showWindowView(m.WinIdList);
            break;
        case "cycle":
            tasksModel.requestActivate(tasksModel.makeModelIndex(row, Dock.nextWindow(windows)));
            break;
        case "activate":
            tasksModel.requestActivate(idx);
            break;
        }
    }
    // The windows of an app's row, in the model's order: title, in front, and KWin's id.
    function windowsOf(row) {
        const list = [];
        const count = tasksModel.rowCount(tasksModel.makeModelIndex(row));
        for (let i = 0; i < count; i++) {
            const idx = tasksModel.makeModelIndex(row, i);
            const ids = tasksModel.data(idx, TaskManager.AbstractTasksModel.WinIdList) || [];
            list.push({
                title: String(tasksModel.data(idx, Qt.DisplayRole) || ""),
                active: tasksModel.data(idx, TaskManager.AbstractTasksModel.IsActive) === true,
                id: ids.length > 0 ? String(ids[0]) : ""
            });
        }
        return list;
    }
    // Bring one window of an app forward, found by its id (rows may have moved since the menu opened).
    function activateWindow(row, id) {
        const windows = windowsOf(row);
        for (let i = 0; i < windows.length; i++) {
            if (windows[i].id === id) {
                tasksModel.requestActivate(tasksModel.makeModelIndex(row, i));
                return;
            }
        }
    }
    // KWin's Window View for just these windows (org.kde.KWin.Effect.WindowView1, the call
    // Plasma's task manager makes); there only while the effect is enabled.
    DBus.DBusServiceWatcher {
        id: windowView
        busType: DBus.BusType.Session
        watchedService: "org.kde.KWin.Effect.WindowView1"
    }
    function showWindowView(winIds) {
        DBus.SessionBus.asyncCall({
            service: "org.kde.KWin.Effect.WindowView1", path: "/org/kde/KWin/Effect/WindowView1",
            iface: "org.kde.KWin.Effect.WindowView1", member: "activate",
            arguments: [Array.from(winIds || []).map(s => String(s))], signature: "(as)"
        });
    }
    function newInstance(row, m) {
        if (m.IsStartup) return;
        markLaunching(launchKey(m));
        tasksModel.requestNewInstance(tasksModel.makeModelIndex(row));
    }

    // Only the dock's own panel loses its background, only at the bottom of the screen (never the
    // top bar), and only while the dock is in it. Removing the widget gives the background back at
    // once: libplasma emits destroyedChanged(true) while the widget is still alive (Remove with its
    // Undo notification, a script's remove(), a layout change), and destroyedChanged(false) on Undo.
    // `aevora-dock classic` also sets releasePanel just before it removes the dock.
    readonly property bool ownsPanel: Plasmoid.formFactor === PlasmaCore.Types.Horizontal
                                      && Plasmoid.location === PlasmaCore.Types.BottomEdge
    property bool removed: false
    readonly property bool clearsPanel: ownsPanel && !removed && !Plasmoid.configuration.releasePanel
    // The containment whose background this widget switched off, and what it had before. A QtObject
    // property drops to null once that containment is gone.
    property QtObject clearedPanel: null
    property int clearedPanelHints: PlasmaCore.Types.StandardBackground
    function syncPanelBackground() {
        const want = clearsPanel ? Plasmoid.containment : null;
        if (want === clearedPanel) return;
        if (clearedPanel) clearedPanel.backgroundHints = clearedPanelHints;
        clearedPanel = null;
        if (want) {
            clearedPanelHints = want.backgroundHints;
            want.backgroundHints = PlasmaCore.Types.NoBackground;
            clearedPanel = want;
        }
        fitPanelInput(!!want);
    }
    onClearsPanelChanged: { fitTries = 0; syncPanelBackground(); }

    // Input (R8-3): Plasma's input region for a panel runs from the top of its background's mask to
    // the screen edge (panelview.cpp updateMask); with the background off that mask is empty and
    // the whole 130 px window took clicks, the 44 px above the glass on the window below (Dele,
    // 6 Dec 20:48: Claude Desktop's model picker). So the glass becomes the mask's source: the
    // view's `panelMask` is bound to the glass item's mask, and the view's background band (its
    // x,y offsets that mask, and the containment is centred in it) is moved to the glass's top
    // with the containment pinned where it was. Plasma 6.8's own view items (Panel.qml), found by
    // walking up from the dock; nothing happens if the view is not laid out that way.
    property var panelView: null      // Panel.qml root: has panelMask
    property var panelBand: null      // floatingTranslucentItem: the mask's source and offset
    property var panelHolder: null    // containmentParent: centred in the band
    property Item dockItem: null      // the view (fullRepresentation is its own component scope)
    // The view is parented into the panel after it completes, so the walk up is tried again on
    // each parent change and, until it reaches the panel's root, every half second, at most
    // fitRetryMax times (about 20 s); a change of clearsPanel starts the count again.
    readonly property int fitRetryMax: 40
    property int fitTries: 0
    Timer {
        id: fitRetry
        interval: 500
        repeat: true
        running: root.clearsPanel && !root.panelView && !!root.dockItem && root.fitTries < root.fitRetryMax
        onTriggered: { root.fitTries++; root.fitPanelInput(true); }
    }
    function fitPanelInput(on) {
        if (on && !dockItem) return;   // before the view is built; the view calls again once it is
        try {
            if (on && !panelView) {
                let holder = null, it = dockItem;
                while (it && it.panelMask === undefined) { holder = it; it = it.parent; }
                const band = holder && holder.anchors ? (holder.anchors.centerIn || null) : null;
                if (!it || !band || typeof band.mask === "undefined") return;
                console.info("Aevora Dock: panel input mask fitted to the glass");
                const x = holder.x, y = holder.y;
                holder.anchors.centerIn = undefined;
                holder.x = x;
                holder.y = y;
                panelView = it; panelBand = band; panelHolder = holder;
                panelView.panelMask = Qt.binding(() => dockItem.maskItem.mask);
            }
            if (!panelView) return;
            if (on) {
                panelBand.y = Qt.binding(() => panelHolder.y + panelHolder.height - dockItem.glassHeight);
                panelBand.height = Qt.binding(() => dockItem.glassHeight);
            } else {
                panelBand.y = Qt.binding(() => panelHolder.y);
                panelBand.height = Qt.binding(() => panelHolder.height);
                panelHolder.anchors.centerIn = panelBand;
                panelView.panelMask = Qt.binding(() => panelBand.mask);
                panelView = null; panelBand = null; panelHolder = null;
            }
        } catch (e) {
            console.warn("Aevora Dock: panel input mask not fitted:", e);
        }
    }
    Connections {
        target: Plasmoid
        function onDestroyedChanged(destroyed) { root.removed = destroyed; }
        function onContainmentChanged() { root.syncPanelBackground(); }
    }
    Component.onCompleted: {
        syncPanelBackground();
        settingsLive = true;
    }
    // Fallback only: by now the applet and its containment may be half gone.
    Component.onDestruction: {
        try {
            if (clearedPanel) clearedPanel.backgroundHints = clearedPanelHints;
        } catch (e) {
        }
        clearedPanel = null;
    }

    TaskManager.TasksModel {
        id: tasksModel
        property bool ready: false

        // One icon per app, pinned apps in their place (as the Icons-only Task Manager does).
        groupMode: TaskManager.TasksModel.GroupApplications
        groupInline: false
        sortMode: TaskManager.TasksModel.SortManual
        separateLaunchers: true
        launchInPlace: true
        hideActivatedLaunchers: true
        screenGeometry: Plasmoid.containment ? Plasmoid.containment.screenGeometry : Qt.rect(0, 0, 0, 0)

        onLauncherListChanged: {
            if (ready) Plasmoid.configuration.launchers = launcherList;
        }
        // The dock shows the model only once the pins are in (as the Icons-only Task Manager does).
        Component.onCompleted: {
            launcherList = Plasmoid.configuration.launchers;
            ready = true;
        }
    }
    Connections {
        target: Plasmoid.configuration
        function onLaunchersChanged() {
            if (tasksModel.launcherList.join("\n") !== Plasmoid.configuration.launchers.join("\n"))
                tasksModel.launcherList = Plasmoid.configuration.launchers;
        }
    }

    // Full or empty trash icon: the trash folder is watched for changes. A new user has no trash
    // folder until the first file is trashed, and FolderListModel then lists its working directory
    // instead (folder reads back as that once loaded, without a folderChanged), so the dock looks
    // again every few seconds until the folder is there. It never creates the folder.
    FolderListModel {
        id: trashFiles
        readonly property string path: StandardPaths.writableLocation(StandardPaths.GenericDataLocation) + "/Trash/files"
        readonly property bool watching: status === FolderListModel.Ready && folder.toString() === path
        readonly property bool full: watching && count > 0
        folder: path
        showHidden: true
        showDirs: true
        showDotAndDotDot: false
    }
    Timer {
        interval: 10000
        repeat: true
        running: !trashFiles.watching && Plasmoid.configuration.showTrash
        onTriggered: trashFiles.folder = trashFiles.path
    }

    // A window's entry (or the separator after them) in an app's menu, added by addWindows().
    Component {
        id: windowItemComponent
        PlasmaExtras.MenuItem {}
    }
    Component {
        id: taskMenuComponent
        PlasmaExtras.Menu {
            id: menu
            property Item task
            property string name
            property string launcherUrl
            property bool isRunning
            property string pinAction      // dock.js pinAction(): "keep", "remove" or ""
            placement: PlasmaExtras.Menu.TopPosedLeftAlignedPopup

            // An app with several windows lists them first, by title, the one in front checked;
            // choosing one brings just that window forward (window picker).
            function addWindows(row, windows) {
                if (windows.length < 2) return;
                for (let i = 0; i < windows.length; i++) {
                    const w = windows[i];
                    const item = windowItemComponent.createObject(menu, {
                        text: Dock.windowMenuText(w.title, menu.name),
                        checkable: w.active, checked: w.active
                    });
                    item.clicked.connect(() => root.activateWindow(row, w.id));
                    menu.addMenuItem(item, openItem);
                }
                menu.addMenuItem(windowItemComponent.createObject(menu, { separator: true }), openItem);
            }

            PlasmaExtras.MenuItem { section: true; text: menu.name }
            PlasmaExtras.MenuItem {
                id: openItem
                text: i18n("Open")
                icon: "system-run"
                visible: !menu.isRunning
                onClicked: if (menu.task) menu.task.activated()
            }
            PlasmaExtras.MenuItem {
                text: i18n("New Window")
                icon: "window-new"
                visible: menu.isRunning
                onClicked: if (menu.task) menu.task.middleClicked()
            }
            PlasmaExtras.MenuItem { separator: true; visible: menu.pinAction !== "" }
            PlasmaExtras.MenuItem {
                text: menu.pinAction === "remove" ? i18n("Remove from Dock") : i18n("Keep in Dock")
                icon: menu.pinAction === "remove" ? "window-unpin" : "window-pin"
                visible: menu.pinAction !== ""
                onClicked: {
                    if (menu.pinAction === "remove") tasksModel.requestRemoveLauncher(menu.launcherUrl);
                    else tasksModel.requestAddLauncher(menu.launcherUrl);
                }
            }
            PlasmaExtras.MenuItem { separator: true; visible: menu.isRunning }
            PlasmaExtras.MenuItem {
                // Closes every window of the app.
                text: i18n("Quit")
                icon: "application-exit"
                visible: menu.isRunning
                onClicked: if (menu.task) tasksModel.requestClose(tasksModel.makeModelIndex(menu.task.row))
            }
            onStatusChanged: {
                if (status === PlasmaExtras.Menu.Closed) destroy();
            }
        }
    }
    Component {
        id: trashMenuComponent
        PlasmaExtras.Menu {
            id: trashMenu
            placement: PlasmaExtras.Menu.TopPosedLeftAlignedPopup
            PlasmaExtras.MenuItem { section: true; text: i18n("Trash") }
            PlasmaExtras.MenuItem {
                text: i18n("Open")
                icon: "document-open-folder"
                onClicked: Qt.openUrlExternally("trash:/")
            }
            onStatusChanged: {
                if (status === PlasmaExtras.Menu.Closed) destroy();
            }
        }
    }

    // A stack's pop-up (R21): Aevora Stack's grid above the stack's icon.
    PlasmaCore.Dialog {
        id: stackPopup
        property string folder: ""
        type: PlasmaCore.Dialog.PopupMenu
        location: PlasmaCore.Types.BottomEdge
        hideOnWindowDeactivate: true
        flags: Qt.WindowStaysOnTopHint
        mainItem: Loader {
            active: stackPopup.folder !== ""
            width: item ? item.implicitWidth : 0
            height: item ? item.implicitHeight : 0
            source: Qt.resolvedUrl("../../../org.aevora.stack/contents/ui/StackGrid.qml")
            onLoaded: { item.folder = Qt.binding(() => stackPopup.folder); item.opened.connect(() => stackPopup.visible = false); }
        }
        function show(icon, folder) {
            if (visible && stackPopup.folder === folder) { visible = false; return; }
            stackPopup.folder = folder;
            visualParent = icon;
            visible = true;
        }
    }
    function removeStack(folder) {
        Plasmoid.configuration.stacks = root.stacks.filter(s => s !== folder);
    }
    Component {
        id: stackMenuComponent
        PlasmaExtras.Menu {
            id: stackMenu
            property string folder: ""
            placement: PlasmaExtras.Menu.TopPosedLeftAlignedPopup
            PlasmaExtras.MenuItem {
                text: i18n("Open in Dolphin")
                icon: "system-file-manager"
                onClicked: Qt.openUrlExternally("file://" + Stack.resolve(stackMenu.folder, root.places))
            }
            PlasmaExtras.MenuItem {
                text: i18n("Remove from Dock")
                icon: "list-remove"
                onClicked: root.removeStack(stackMenu.folder)
            }
            onStatusChanged: {
                if (status === PlasmaExtras.Menu.Closed) destroy();
            }
        }
    }
    readonly property var places: ({
        home: Stack.toPath(StandardPaths.writableLocation(StandardPaths.HomeLocation)),
        download: Stack.toPath(StandardPaths.writableLocation(StandardPaths.DownloadLocation)),
        documents: Stack.toPath(StandardPaths.writableLocation(StandardPaths.DocumentsLocation)) })

    fullRepresentation: Item {
        id: dock

        readonly property bool showTrash: Plasmoid.configuration.showTrash
        readonly property int taskCount: taskRepeater.count
        // Stacks (R21) sit after the apps and before the trash, past the separator.
        readonly property int stackCount: root.stacks.length
        readonly property int trashIndex: taskCount + stackCount
        readonly property int count: trashIndex + (showTrash ? 1 : 0)
        readonly property int sepIndex: (showTrash || stackCount > 0) && taskCount > 0 ? taskCount : -1

        // Geometry (magnify.js): the resting icon size, and as much zoom as the panel is tall for.
        readonly property var base: Magnify.options({ iconSize: Plasmoid.configuration.iconSize,
                                                      maxScale: Plasmoid.configuration.maxScale })
        readonly property var o: Magnify.options({
            iconSize: base.iconSize,
            maxScale: root.reducedMotion || !Plasmoid.configuration.magnification ? 1 : Magnify.fittingScale(height, base)
        })
        readonly property real restLength: Magnify.restLength(count, sepIndex, o)
        readonly property real restLeft: Math.round((width - restLength) / 2)
        readonly property real glassHeight: Magnify.glassHeight(o)
        readonly property real rise: o.iconSize * (o.maxScale - 1)

        readonly property Item maskItem: inputMask
        Component.onCompleted: {
            root.dockItem = dock;
            root.fitPanelInput(root.clearsPanel);
        }
        onParentChanged: root.fitPanelInput(root.clearsPanel)
        // The glass's shape as a region, for the panel's input mask (fitPanelInput): its top is
        // what counts, Plasma takes input from there down to the screen edge, window-wide.
        KSvg.FrameSvgItem {
            id: inputMask
            visible: false
            imagePath: "widgets/panel-background"
            x: glass.x
            y: glass.y
            width: glass.width
            height: glass.height
        }

        Layout.minimumWidth: Magnify.length(count, sepIndex, o)
        Layout.preferredWidth: Layout.minimumWidth
        Layout.maximumWidth: Layout.minimumWidth
        Layout.fillHeight: true

        // Pointer: `targetCursor` follows it on the resting strip; `cursor` eases after it, and
        // `zoom` eases in when the pointer reaches the dock and out when it leaves.
        property bool engaged: false
        property real targetCursor: 0
        property real cursor: targetCursor
        Behavior on cursor {
            enabled: dock.zoom > 0.02
            NumberAnimation { duration: Kirigami.Units.shortDuration; easing.type: Easing.OutCubic }
        }
        property real zoom: engaged ? 1 : 0
        Behavior on zoom {
            NumberAnimation { duration: Kirigami.Units.longDuration; easing.type: Easing.OutCubic }
        }
        readonly property var geo: Magnify.layout(count, sepIndex, cursor, zoom, o)
        readonly property int hoveredIndex: engaged && dragFrom < 0 ? Magnify.indexAt(count, sepIndex, targetCursor, o) : -1

        // Drag to reorder, as on macOS (Dele, 6 Dec; reorder.js): the dragged icon follows the
        // pointer and the zoom with it, the others slide aside to show the slot it would land in,
        // and the drop moves the row in the task model (TasksModel.move, Plasma's manual sort). A
        // pinned app's new place is saved in the pins (syncLaunchers updates launcherList, which
        // onLauncherListChanged writes to the configuration); an open app that is not pinned keeps
        // its place only until the session ends, as on macOS. Escape gives the drag up; the trash
        // stays at the end. With reduced motion the icons move without sliding.
        property int dragFrom: -1           // row being dragged, -1: none
        property int dragTo: -1             // slot it would land in
        property real dragX: 0              // pointer on the resting strip
        property var dragRange: ({ lo: 0, hi: 0 })
        property bool dragPinned: false
        property bool settling: false       // icons still sliding after a drop or Escape
        readonly property bool sliding: dragFrom >= 0 || settling
        property int statusBeforeDrag: PlasmaCore.Types.PassiveStatus
        Timer {
            id: settle
            interval: Kirigami.Units.longDuration
            onTriggered: dock.settling = false
        }
        // A launcher (IsLauncher) or a window standing in a launcher's place: TasksModel.move()
        // keeps these before the other apps.
        function isPinned(m) {
            if (m.IsLauncher === true) return true;
            const url = m.LauncherUrlWithoutIcon ? m.LauncherUrlWithoutIcon.toString() : "";
            return m.IsWindow === true && url !== "" && tasksModel.launcherPosition(url) >= 0;
        }
        function startDrag(row, x) {
            const pinned = [];
            for (let i = 0; i < taskCount; i++) {
                const it = taskRepeater.itemAt(i);
                pinned.push(it ? isPinned(it.model) : false);
            }
            dragRange = Reorder.allowedRange(pinned, row);
            dragPinned = pinned[row] === true;
            settle.stop();
            settling = false;
            dragFrom = row;
            moveDrag(x);
            // Escape needs the keyboard: Plasma's panel takes it only while one of its widgets
            // accepts input (PanelView::refreshStatus), and gives it back to the window after.
            statusBeforeDrag = Plasmoid.status;
            Plasmoid.status = PlasmaCore.Types.AcceptingInputStatus;
            dock.forceActiveFocus();
        }
        function moveDrag(x) {
            if (dragFrom < 0) return;
            dragX = Math.max(0, Math.min(restLength, x - restLeft));
            engaged = true;
            targetCursor = dragX;
            dragTo = Reorder.slotAt(Magnify.restStarts(count, sepIndex, o), Magnify.slot(o), dragX, dragRange.lo, dragRange.hi);
        }
        function endDrag(drop) {
            if (dragFrom < 0) return;
            const from = dragFrom, to = dragTo, pinnedMove = dragPinned;
            const item = taskRepeater.itemAt(from);
            const dropX = item ? item.x : 0;
            if (!drop && item) item.cancelDrag();
            settling = true;
            settle.restart();
            dragFrom = -1;
            dragTo = -1;
            Plasmoid.status = statusBeforeDrag;
            const moved = drop && from !== to && tasksModel.move(from, to);
            if (moved && pinnedMove) tasksModel.syncLaunchers();
            // The icon now at its new row (the task model moves rows, so normally the same one).
            const landed = taskRepeater.itemAt(moved ? to : from);
            if (landed) landed.land(dropX);
            track();
        }
        Keys.onEscapePressed: event => { dock.endDrag(false); event.accepted = true; }
        // An app opening or closing mid-drag shifts the rows: the drag is given up.
        Connections {
            target: tasksModel
            function onRowsInserted() { dock.endDrag(false); }
            function onRowsRemoved() { dock.endDrag(false); }
            function onModelReset() { dock.endDrag(false); }
        }

        // The zoom starts on the resting dock and stays on while the pointer is over the icons it
        // grew; the clear strip above them does nothing. While dragging, the drag leads.
        function track() {
            if (dragFrom >= 0) return;
            const p = hover.point.position;
            const reserve = Magnify.extraWidth(o) / 2;
            const inX = p.x >= restLeft - reserve && p.x <= restLeft + restLength + reserve;
            if (!hover.hovered || !inX) engaged = false;
            else if (p.y >= height - glassHeight) engaged = true;
            else if (p.y < height - glassHeight - rise) engaged = false;
            if (engaged) targetCursor = Math.max(0, Math.min(restLength, p.x - restLeft));
        }
        HoverHandler {
            id: hover
            onPointChanged: dock.track()
            onHoveredChanged: dock.track()
        }

        // The glass dock: Aevora's panel glass (widgets/panel-background) drawn here, since the
        // panel's own frame is off. No blur behind it, so the fill is the theme's translucent one.
        Rectangle {
            id: glass
            x: dock.restLeft + dock.geo.left
            width: dock.geo.right - dock.geo.left
            y: dock.height - dock.glassHeight
            height: dock.glassHeight
            radius: 22
            color: Qt.alpha(Kirigami.Theme.backgroundColor, 0.84)
            border.width: 1
            border.color: Qt.alpha(Kirigami.Theme.textColor, 0.10)
            Rectangle {
                anchors.fill: parent
                anchors.margins: 1
                radius: parent.radius - 1
                color: "transparent"
                border.width: 1
                border.color: Qt.alpha("#ffffff", Kirigami.Theme.backgroundColor.hslLightness < 0.5 ? 0.10 : 0.30)
            }
        }
        // Thin line between the apps and the trash.
        Rectangle {
            visible: dock.sepIndex > 0
            readonly property var before: dock.geo.items[dock.sepIndex - 1]
            readonly property var after: dock.geo.items[dock.sepIndex]
            width: 1
            height: dock.glassHeight * 0.56
            x: before && after ? Math.round(dock.restLeft + (before.x + before.width + after.x) / 2) : 0
            y: dock.height - dock.glassHeight + (dock.glassHeight - height) / 2
            color: Qt.alpha(Kirigami.Theme.textColor, 0.22)
        }

        Repeater {
            id: taskRepeater
            model: tasksModel.ready ? tasksModel : null
            delegate: DockIcon {
                id: task
                required property var model
                required property int index
                readonly property int row: index
                readonly property string key: root.launchKey(model)
                // Slot while another icon is dragged (reorder.js), slid there unless motion is reduced.
                readonly property int slotTarget: dock.dragFrom < 0 ? index : Reorder.slotOf(index, dock.dragFrom, dock.dragTo)
                property real slotPos: slotTarget
                Behavior on slotPos {
                    enabled: dock.sliding && !root.reducedMotion
                    NumberAnimation { duration: Kirigami.Units.longDuration; easing.type: Easing.OutCubic }
                }
                readonly property var place: Reorder.placeAt(dock.geo.items, slotPos)
                // The dragged icon is centred under the pointer, as large as the slot it would take.
                readonly property var dragPlace: dock.geo.items[dock.dragTo] || place
                // After the drop the icon glides from where it was let go into its slot.
                property real landing: 0
                NumberAnimation {
                    id: landAnim
                    target: task
                    property: "landing"
                    to: 0
                    duration: Kirigami.Units.longDuration
                    easing.type: Easing.OutCubic
                }
                function land(fromX) {
                    landAnim.stop();
                    landing = 0;
                    if (root.reducedMotion) return;
                    landing = fromX - x;
                    landAnim.start();
                }

                dragging: dock.dragFrom === index
                z: dragging || landing !== 0 ? 1 : 0
                x: dragging ? dock.restLeft + dock.dragX - width / 2 : dock.restLeft + place.x + landing
                slotWidth: dragging ? dragPlace.width : place.width
                zoomScale: dragging ? dragPlace.scale : place.scale
                opts: dock.o
                source: model.decoration
                label: model.AppName || model.display || ""
                running: model.IsWindow === true
                windowCount: model.IsGroupParent === true ? (model.ChildCount || 0) : 1
                starting: model.IsStartup === true
                launching: model.IsStartup === true || (root.launching[key] !== undefined && model.IsWindow !== true)
                attention: model.IsDemandingAttention === true
                hovered: dock.hoveredIndex === index
                reducedMotion: root.reducedMotion

                onRunningChanged: if (running) root.stopLaunching(key)
                Component.onCompleted: if (running) root.stopLaunching(key)
                onActivated: root.activate(index, model)
                onMiddleClicked: root.newInstance(index, model)
                onDragStarted: px => dock.startDrag(index, px)
                onDragMoved: px => dock.moveDrag(px)
                onDropped: dock.endDrag(true)
                onDragCanceled: dock.endDrag(false)
                onContextMenuRequested: {
                    const url = model.LauncherUrlWithoutIcon ? model.LauncherUrlWithoutIcon.toString() : "";
                    const menu = taskMenuComponent.createObject(task, {
                        task: task, name: label, launcherUrl: url,
                        isRunning: model.IsWindow === true,
                        pinAction: Dock.pinAction(url, model.HasLauncher === true, url !== "" ? tasksModel.launcherPosition(url) : -1)
                    });
                    if (model.IsGroupParent === true) menu.addWindows(index, root.windowsOf(index));
                    menu.visualParent = task;
                    menu.openRelative();
                }
            }
        }

        Repeater {
            model: root.stacks
            delegate: DockIcon {
                id: stack
                required property string modelData
                required property int index
                draggable: false
                readonly property var place: dock.geo.items[dock.taskCount + index] || { x: 0, width: 0, scale: 1 }
                x: dock.restLeft + place.x
                slotWidth: place.width
                zoomScale: place.scale
                opts: dock.o
                source: Stack.icon(modelData)
                plate: true
                label: Stack.label(modelData, i18n("Downloads"), i18n("Documents"))
                hovered: dock.hoveredIndex === dock.taskCount + index
                reducedMotion: root.reducedMotion
                onActivated: stackPopup.show(stack, modelData)
                onContextMenuRequested: {
                    const menu = stackMenuComponent.createObject(stack, { folder: modelData });
                    menu.visualParent = stack;
                    menu.openRelative();
                }
            }
        }

        DockIcon {
            id: trash
            visible: dock.showTrash
            draggable: false
            readonly property var place: dock.geo.items[dock.trashIndex] || { x: 0, width: 0, scale: 1 }
            x: dock.restLeft + place.x
            slotWidth: place.width
            zoomScale: place.scale
            opts: dock.o
            source: trashFiles.full ? "user-trash-full" : "user-trash"
            label: i18n("Trash")
            hovered: dock.hoveredIndex === dock.trashIndex
            reducedMotion: root.reducedMotion
            onActivated: Qt.openUrlExternally("trash:/")
            onContextMenuRequested: {
                const menu = trashMenuComponent.createObject(trash);
                menu.visualParent = trash;
                menu.openRelative();
            }
        }
    }
}
