// Aevora Dock (Release five, Dele 6 Dec): the Signature layout's dock, made to feel like macOS.
// Pinned and open apps (one icon per app), magnified under the pointer, pushing neighbours aside;
// an app bounces while it starts and a few times when it asks for attention; a small dot marks
// open apps and the app's name shows above the icon under the pointer. The trash sits at the end.
//
// The dock panel is as tall as the largest icon: the strip above the resting dock is the room the
// zoom grows into (Dele accepted that maximised windows stop above it). Plasma would paint the
// panel's own glass over that whole strip, so this widget switches its panel's background off
// (its containment's backgroundHints; Plasma 6.8 Panel.qml then draws no panel frame and
// panelview.cpp turns blur off) and draws its own glass dock at the bottom instead. Only the panel
// holding this widget is affected, and it gets its background back when the widget is removed.
// Pins are kept in "launchers", in the Icons-only Task Manager's format. Original Aevora work.
import QtQuick
import QtQuick.Layouts
import QtCore
import Qt.labs.folderlistmodel
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.extras as PlasmaExtras
import org.kde.kirigami as Kirigami
import org.kde.taskmanager as TaskManager

import "../code/magnify.js" as Magnify

PlasmoidItem {
    id: root

    preferredRepresentation: fullRepresentation
    Plasmoid.backgroundHints: PlasmaCore.Types.NoBackground
    Plasmoid.constraintHints: Plasmoid.CanFillArea

    // Kirigami's durations follow System Settings' animation speed; "instant" means no motion.
    readonly property bool reducedMotion: Kirigami.Units.longDuration < 1

    // Apps clicked to start: launcher URL -> time (ms) after which the bounce gives up.
    property var launching: ({})
    readonly property int launchTimeout: 5000

    function launchKey(m) {
        const url = m.LauncherUrlWithoutIcon ? m.LauncherUrlWithoutIcon.toString() : "";
        return url !== "" ? url : String(m.AppId || "");
    }
    function markLaunching(key) {
        if (key === "" || reducedMotion) return;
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

    // Click: start a pinned app; bring an app forward, or minimise it when it is in front. An app
    // with several windows brings all of them forward, as on macOS.
    function activate(row, m) {
        const idx = tasksModel.makeModelIndex(row);
        if (m.IsStartup) return;
        if (m.IsLauncher) {
            markLaunching(launchKey(m));
            tasksModel.requestActivate(idx);
        } else if (m.IsActive) {
            tasksModel.requestToggleMinimized(idx);
        } else if (m.IsGroupParent) {
            for (let i = 0; i < m.ChildCount; i++) tasksModel.requestActivate(tasksModel.makeModelIndex(row, i));
        } else {
            tasksModel.requestActivate(idx);
        }
    }
    function newInstance(row, m) {
        if (m.IsStartup) return;
        markLaunching(launchKey(m));
        tasksModel.requestNewInstance(tasksModel.makeModelIndex(row));
    }

    // Only the dock's own panel loses its background, only at the bottom of the screen (never the
    // top bar), and only while the dock is in it.
    readonly property bool ownsPanel: Plasmoid.formFactor === PlasmaCore.Types.Horizontal
                                      && Plasmoid.location === PlasmaCore.Types.BottomEdge
    property bool panelCleared: false
    function setPanelBackground(clear) {
        const c = Plasmoid.containment;
        if (!c || clear === panelCleared) return;
        c.backgroundHints = clear ? PlasmaCore.Types.NoBackground : PlasmaCore.Types.StandardBackground;
        panelCleared = clear;
    }
    onOwnsPanelChanged: setPanelBackground(ownsPanel)
    Component.onCompleted: setPanelBackground(ownsPanel)
    Component.onDestruction: setPanelBackground(false)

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

    // Full or empty trash icon: the trash folder is watched for changes.
    FolderListModel {
        id: trashFiles
        folder: StandardPaths.writableLocation(StandardPaths.GenericDataLocation) + "/Trash/files"
        showHidden: true
        showDirs: true
        showDotAndDotDot: false
    }

    Component {
        id: taskMenuComponent
        PlasmaExtras.Menu {
            id: menu
            property Item task
            property string name
            property string launcherUrl
            property bool isRunning
            property bool pinned
            placement: PlasmaExtras.Menu.TopPosedLeftAlignedPopup

            PlasmaExtras.MenuItem { section: true; text: menu.name }
            PlasmaExtras.MenuItem {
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
            PlasmaExtras.MenuItem { separator: true; visible: menu.launcherUrl !== "" }
            PlasmaExtras.MenuItem {
                text: menu.pinned ? i18n("Remove from Dock") : i18n("Keep in Dock")
                icon: menu.pinned ? "window-unpin" : "window-pin"
                visible: menu.launcherUrl !== ""
                onClicked: {
                    if (menu.pinned) tasksModel.requestRemoveLauncher(menu.launcherUrl);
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

    fullRepresentation: Item {
        id: dock

        readonly property bool showTrash: Plasmoid.configuration.showTrash
        readonly property int taskCount: taskRepeater.count
        readonly property int count: taskCount + (showTrash ? 1 : 0)
        readonly property int sepIndex: showTrash && taskCount > 0 ? taskCount : -1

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
        readonly property int hoveredIndex: engaged ? Magnify.indexAt(count, sepIndex, targetCursor, o) : -1

        // The zoom starts on the resting dock and stays on while the pointer is over the icons it
        // grew; the clear strip above them does nothing.
        function track() {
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
                readonly property var place: dock.geo.items[index] || { x: 0, width: 0, scale: 1 }
                readonly property string key: root.launchKey(model)

                x: dock.restLeft + place.x
                slotWidth: place.width
                zoomScale: place.scale
                opts: dock.o
                source: model.decoration
                label: model.AppName || model.display || ""
                running: model.IsWindow === true
                starting: model.IsStartup === true
                launching: model.IsStartup === true || (root.launching[key] !== undefined && model.IsWindow !== true)
                attention: model.IsDemandingAttention === true
                hovered: dock.hoveredIndex === index
                reducedMotion: root.reducedMotion

                onRunningChanged: if (running) root.stopLaunching(key)
                Component.onCompleted: if (running) root.stopLaunching(key)
                onActivated: root.activate(index, model)
                onMiddleClicked: root.newInstance(index, model)
                onContextMenuRequested: {
                    const url = model.LauncherUrlWithoutIcon ? model.LauncherUrlWithoutIcon.toString() : "";
                    const menu = taskMenuComponent.createObject(task, {
                        task: task, name: label, launcherUrl: url,
                        isRunning: model.IsWindow === true,
                        pinned: url !== "" && tasksModel.launcherPosition(url) >= 0
                    });
                    menu.visualParent = task;
                    menu.openRelative();
                }
            }
        }

        DockIcon {
            id: trash
            visible: dock.showTrash
            readonly property var place: dock.geo.items[dock.taskCount] || { x: 0, width: 0, scale: 1 }
            x: dock.restLeft + place.x
            slotWidth: place.width
            zoomScale: place.scale
            opts: dock.o
            source: trashFiles.count > 0 ? "user-trash-full" : "user-trash"
            label: i18n("Trash")
            hovered: dock.hoveredIndex === dock.taskCount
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
