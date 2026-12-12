// Aevora Start: the Eleven taskbar's Start menu. The Aevora mark in the taskbar opens a panel
// centred on the screen just above the taskbar: a search field, the pinned apps (the launcher
// favourites Kickoff and Kicker share) as a grid with the recently used apps (Recommended) and
// documents (Recent files) below, category chips above it (All, Internet, Office, ...: a chip other
// than All shows every app of that kind instead, by its desktop file's Categories=), an All apps
// list (A-Z, or one category: AI first, then KDE's menu categories), and the user with the power
// menu at the foot. Apps, categories, recent items, search and session actions come from Kicker's
// models, as in Kickoff. Original Aevora work.
import QtQuick
import QtQuick.Layouts
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.components as PC3
import org.kde.plasma.extras as PlasmaExtras
import org.kde.plasma.private.kicker as Kicker
import org.kde.kirigami as Kirigami
import org.kde.kirigamiaddons.components as KirigamiComponents
import org.kde.coreaddons as KCoreAddons
import org.kde.kitemmodels as KItemModels
import org.kde.plasma.plasma5support as P5Support
import "../code/chips.js" as Chips

PlasmoidItem {
    id: root

    property bool showAll: false
    property var appsModel: null                 // Kicker's "All applications" model
    // Kicker's application menu groups ({name, icon, model}), the AI menu first (aevora-ai.menu).
    property var categories: []
    property int category: -1                    // index in categories; -1 is All (A-Z)
    property string chip: "all"                  // the chosen chip's id (chips.js); all is the Pinned page
    property var appCategories: ({})             // desktop id: its Categories= (chips.js parse)
    readonly property int recentMax: 6
    readonly property bool hasRecent: recentModel.count > 0
    readonly property bool hasRecentDocs: recentDocs.count > 0
    readonly property var results: runnerModel.count > 0 ? runnerModel.modelForRow(0) : null
    readonly property var favourites: rootModel.favoritesModel
    readonly property int pad: 24

    preferredRepresentation: fullRepresentation
    Plasmoid.icon: Plasmoid.configuration.icon
    toolTipMainText: i18n("Start")

    Kicker.RootModel {
        id: rootModel
        autoPopulate: false
        appletInterface: root
        flat: true
        sorted: true
        showSeparators: false
        showTopLevelItems: true
        showAllApps: true
        showAllAppsCategorized: false
        showRecentApps: false
        showRecentDocs: false
        showPowerSession: false
        showFavoritesPlaceholder: true
        onRefreshed: root.findAllApps()
        Component.onCompleted: {
            // The favourites store is the one Kickoff uses; seed it only when it is empty.
            favoritesModel.initForClient("org.aevora.start.favorites.instance-" + Plasmoid.id);
            if (!Plasmoid.configuration.favoritesPortedToKAstats) {
                if (favoritesModel.count < 1) {
                    favoritesModel.portOldFavorites(Plasmoid.configuration.favorites);
                }
                Plasmoid.configuration.favoritesPortedToKAstats = true;
            }
            refresh();
        }
    }
    Kicker.RunnerModel {
        id: runnerModel
        appletInterface: root
        mergeResults: true
        favoritesModel: rootModel.favoritesModel
        query: search.text
    }
    // Recommended: recently used apps, newest first (the model Kickoff uses); the documents are
    // Recent files.
    Kicker.RecentUsageModel {
        id: recentModel
        shownItems: Kicker.RecentUsageModel.OnlyApps
        ordering: Kicker.RecentUsageModel.Recent
        favoritesModel: rootModel.favoritesModel
    }
    Kicker.RecentUsageModel {
        id: recentDocs
        shownItems: Kicker.RecentUsageModel.OnlyDocs
        ordering: Kicker.RecentUsageModel.Recent
    }
    // Every installed app's Categories= (Kicker's models do not carry them), read when Kicker
    // (re)reads the apps.
    P5Support.DataSource {
        id: categoryReader
        engine: "executable"
        onNewData: (source, data) => {
            disconnectSource(source);
            root.appCategories = Chips.parse(data["stdout"] || "");
            chipApps.invalidateFilter();
        }
    }
    // The apps of the chosen chip, from the A-Z list.
    KItemModels.KSortFilterProxyModel {
        id: chipApps
        sourceModel: root.chip !== "all" ? root.appsModel : null
        filterRowCallback: (row, parent) => {
            const m = root.appsModel;
            const id = m.data(m.index(row, 0, parent), m.KItemModels.KRoleNames.role("favoriteId"));
            return Chips.matches(root.chip, root.appCategories[Chips.desktopId(id)]);
        }
    }
    onChipChanged: chipApps.invalidateFilter()
    Kicker.SystemModel {
        id: systemModel
        favoritesModel: rootModel.systemFavoritesModel
    }
    KCoreAddons.KUser { id: kuser }

    // The top-level rows of the root model: Kicker's placeholders (KICKER_ALL_MODEL, the
    // favourites) and one row per application menu group.
    function findAllApps() {
        const cats = [];
        let ai = null;
        appsModel = null;
        for (let i = 0; i < rootModel.count; ++i) {
            const m = rootModel.modelForRow(i);
            if (!m) continue;
            if (m.description === "KICKER_ALL_MODEL") { appsModel = m; continue; }
            if (m.description.startsWith("KICKER_") || m === rootModel.favoritesModel) continue;
            const c = { name: rootModel.labelForRow(i), model: m,
                        icon: rootModel.data(rootModel.index(i, 0), Qt.DecorationRole) };
            // aevora-ai.directory: Name=AI
            if (c.name === "AI") ai = c; else cats.push(c);
        }
        if (ai) cats.unshift(ai);
        root.category = -1;
        categories = cats;
        categoryReader.connectSource(Chips.COMMAND);
    }
    function open(model, row) {
        model.trigger(row, "", null);
        menu.visible = false;
    }
    function openChipApp(row) {
        open(root.appsModel, chipApps.mapToSource(chipApps.index(row, 0)).row);
    }
    // id is a SystemModel favoriteId: suspend, reboot, shutdown, logout, lock-screen.
    function leave(id) {
        const role = systemModel.KItemModels.KRoleNames.role("favoriteId");
        for (let i = 0; i < systemModel.count; ++i) {
            if (systemModel.data(systemModel.index(i, 0), role) === id) {
                menu.visible = false;
                systemModel.trigger(i, "", null);
                return;
            }
        }
    }

    // Meta (or the launcher shortcut) opens and closes the menu.
    Connections {
        target: Plasmoid
        function onActivated() { menu.visible = !menu.visible; }
    }

    fullRepresentation: MouseArea {
        id: button
        property bool wasOpen: false
        readonly property real panelThickness: Window.window ? Window.window.height : height
        Layout.minimumWidth: height
        Layout.maximumWidth: height
        hoverEnabled: true
        onPressed: wasOpen = menu.visible
        onClicked: menu.visible = !wasOpen
        Component.onCompleted: root.buttonItem = button

        Rectangle {
            anchors.fill: parent
            anchors.margins: Kirigami.Units.smallSpacing
            radius: 4
            color: Kirigami.Theme.textColor
            opacity: menu.visible ? 0.14 : button.containsMouse ? 0.08 : 0
        }
        Kirigami.Icon {
            anchors.centerIn: parent
            width: Math.round(button.height * 0.6)  // as large as the task icons
            height: width
            source: Plasmoid.icon
            active: button.containsMouse
        }
    }
    property Item buttonItem: null

    PlasmaCore.Dialog {
        id: menu
        readonly property rect screen: Plasmoid.containment ? Plasmoid.containment.screenGeometry : Qt.rect(0, 0, 1920, 1080)
        readonly property real thickness: root.buttonItem ? root.buttonItem.panelThickness : 48
        type: PlasmaCore.Dialog.PopupMenu
        flags: Qt.WindowStaysOnTopHint
        location: PlasmaCore.Types.Floating
        hideOnWindowDeactivate: true
        // Centred on the screen, not over the button, just above the taskbar.
        x: screen.x + Math.round((screen.width - width) / 2)
        y: screen.y + screen.height - thickness - height - Kirigami.Units.largeSpacing
        onVisibleChanged: {
            if (visible) {
                search.text = "";
                root.showAll = false;
                root.category = -1;
                root.chip = "all";
                menu.requestActivate();
                search.forceActiveFocus();
            }
        }

        mainItem: FocusScope {
            width: 640 - menu.margins.left - menu.margins.right
            height: 720 - menu.margins.top - menu.margins.bottom
            Keys.onEscapePressed: menu.visible = false

            ColumnLayout {
                anchors.fill: parent
                spacing: 0

                PlasmaExtras.SearchField {
                    id: search
                    Layout.fillWidth: true
                    Layout.margins: root.pad
                    Layout.bottomMargin: Kirigami.Units.gridUnit
                    focus: true
                    placeholderText: i18n("Search for apps, settings and documents")
                    Keys.onEscapePressed: menu.visible = false
                    Keys.onReturnPressed: if (root.results && root.results.count > 0) root.open(root.results, 0)
                    Keys.onEnterPressed: if (root.results && root.results.count > 0) root.open(root.results, 0)
                }

                // The category chips: All (the Pinned page) first; one at a time.
                Flow {
                    id: chipRow
                    visible: search.text === "" && !root.showAll
                    Layout.fillWidth: true
                    Layout.leftMargin: root.pad
                    Layout.rightMargin: root.pad
                    Layout.bottomMargin: Kirigami.Units.largeSpacing
                    spacing: Kirigami.Units.smallSpacing * 1.5
                    Repeater {
                        model: Chips.CHIPS
                        delegate: Chip {}
                    }
                }

                // Heading row: "Pinned" (or the chip's name) with All apps, or "All apps" with Back.
                RowLayout {
                    visible: search.text === ""
                    Layout.fillWidth: true
                    Layout.leftMargin: root.pad + Kirigami.Units.smallSpacing
                    Layout.rightMargin: root.pad
                    Kirigami.Heading {
                        level: 4
                        text: root.showAll ? i18n("All apps")
                            : root.chip !== "all" ? i18n(Chips.chip(root.chip).label) : i18n("Pinned")
                        Layout.fillWidth: true
                    }
                    PC3.Button {
                        text: root.showAll ? i18nc("back to the pinned apps", "‹ Back") : i18n("All apps ›")
                        onClicked: root.showAll = !root.showAll
                    }
                }

                GridView {
                    id: pinned
                    // Two rows when Recommended is shown below, else the whole page.
                    readonly property int rows: Math.max(1, Math.min(2, Math.ceil(count / 6)))
                    visible: search.text === "" && !root.showAll && root.chip === "all"
                    Layout.fillWidth: true
                    Layout.fillHeight: !root.hasRecent && !root.hasRecentDocs
                    Layout.preferredHeight: rows * cellHeight
                    Layout.margins: root.pad
                    Layout.topMargin: Kirigami.Units.largeSpacing
                    Layout.bottomMargin: root.hasRecent || root.hasRecentDocs ? Kirigami.Units.largeSpacing : root.pad
                    clip: true
                    model: root.favourites
                    cellWidth: Math.floor(width / 6)
                    cellHeight: 32 + Kirigami.Theme.defaultFont.pixelSize * 3 + Kirigami.Units.largeSpacing * 3
                    delegate: Tile {
                        id: tileItem
                        width: pinned.cellWidth
                        height: pinned.cellHeight
                        onOpenRequested: root.open(root.favourites, index)
                        onMenuRequested: (x, y) => { pinnedMenu.row = index; pinnedMenu.favoriteId = model.favoriteId;
                                                     pinnedMenu.visualParent = tileItem; pinnedMenu.open(x, y); }
                    }
                }

                // Recommended: up to six recently used apps and documents, two columns; hidden
                // when there are none.
                Kirigami.Heading {
                    visible: pinned.visible && root.hasRecent
                    level: 4
                    text: i18n("Recommended")
                    Layout.fillWidth: true
                    Layout.leftMargin: root.pad + Kirigami.Units.smallSpacing
                    Layout.rightMargin: root.pad
                }
                GridView {
                    id: recommended
                    visible: pinned.visible && root.hasRecent
                    Layout.fillWidth: true
                    Layout.margins: root.pad
                    Layout.topMargin: Kirigami.Units.largeSpacing
                    Layout.bottomMargin: recentFiles.visible ? Kirigami.Units.largeSpacing : root.pad
                    interactive: false
                    clip: true
                    model: root.hasRecent ? recentModel : null
                    cellWidth: Math.floor(width / 2)
                    cellHeight: Kirigami.Units.gridUnit * 2.8
                    // Only the first rows are shown: at most recentMax items.
                    Layout.preferredHeight: Math.ceil(Math.min(recentModel.count, root.recentMax) / 2) * cellHeight
                    delegate: RecentTile {
                        width: recommended.cellWidth
                        height: recommended.cellHeight
                        visible: index < root.recentMax
                        onOpenRequested: root.open(recentModel, index)
                    }
                }
                // Recent files: up to six recently used documents, one row of small tiles.
                Kirigami.Heading {
                    visible: recentFiles.visible
                    level: 4
                    text: i18n("Recent files")
                    Layout.fillWidth: true
                    Layout.leftMargin: root.pad + Kirigami.Units.smallSpacing
                    Layout.rightMargin: root.pad
                }
                GridView {
                    id: recentFiles
                    visible: pinned.visible && root.hasRecentDocs
                    Layout.fillWidth: true
                    Layout.margins: root.pad
                    Layout.topMargin: Kirigami.Units.largeSpacing
                    Layout.preferredHeight: cellHeight
                    interactive: false
                    clip: true
                    model: root.hasRecentDocs ? recentDocs : null
                    cellWidth: Math.floor(width / root.recentMax)
                    cellHeight: Kirigami.Units.iconSizes.medium + Kirigami.Units.gridUnit + Kirigami.Units.largeSpacing * 2
                    delegate: FileTile {
                        width: recentFiles.cellWidth
                        height: recentFiles.cellHeight
                        visible: index < Math.min(recentDocs.count, root.recentMax)
                        onOpenRequested: root.open(recentDocs, index)
                    }
                }
                Item {  // keeps Recommended and Recent files under Pinned when they are short
                    visible: recommended.visible || recentFiles.visible
                    Layout.fillHeight: true
                }

                // A chip other than All: every app of that kind, as Pinned's tiles.
                GridView {
                    id: chipGrid
                    visible: search.text === "" && !root.showAll && root.chip !== "all"
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.margins: root.pad
                    Layout.topMargin: Kirigami.Units.largeSpacing
                    clip: true
                    model: visible ? chipApps : null
                    cellWidth: Math.floor(width / 6)
                    cellHeight: pinned.cellHeight
                    delegate: Tile {
                        id: chipTile
                        width: chipGrid.cellWidth
                        height: chipGrid.cellHeight
                        onOpenRequested: root.openChipApp(index)
                        onMenuRequested: (x, y) => { appMenu.favoriteId = model.favoriteId;
                                                     appMenu.visualParent = chipTile; appMenu.open(x, y); }
                    }
                }

                // All apps: the categories beside the list (All, the A-Z list, first).
                RowLayout {
                    visible: search.text === "" && root.showAll
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.margins: root.pad
                    Layout.topMargin: Kirigami.Units.largeSpacing
                    spacing: Kirigami.Units.largeSpacing

                    ListView {
                        id: categoryList
                        Layout.preferredWidth: Kirigami.Units.gridUnit * 9
                        Layout.fillHeight: true
                        clip: true
                        model: root.showAll ? [{ name: i18nc("all the apps, not one category", "All"), icon: "applications-all-symbolic" }].concat(root.categories) : []
                        delegate: CategoryRow {
                            width: categoryList.width
                            selected: index - 1 === root.category
                            onClicked: { root.category = index - 1; allApps.positionViewAtBeginning(); }
                        }
                    }
                    Kirigami.Separator { Layout.fillHeight: true }

                    ListView {
                        id: allApps
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        clip: true
                        model: root.showAll ? (root.category < 0 ? root.appsModel : root.categories[root.category].model) : null
                        // Letter headings in the A-Z list; a category is one short list.
                        section.property: root.category < 0 ? "group" : ""
                        section.criteria: ViewSection.FirstCharacter
                        section.delegate: Kirigami.Heading {
                            required property string section
                            level: 5
                            text: section.toUpperCase()
                            leftPadding: Kirigami.Units.largeSpacing
                            topPadding: Kirigami.Units.largeSpacing
                            bottomPadding: Kirigami.Units.smallSpacing
                        }
                        delegate: AppRow {
                            id: appItem
                            width: allApps.width
                            onOpenRequested: root.open(allApps.model, index)
                            onMenuRequested: (x, y) => { appMenu.favoriteId = model.favoriteId;
                                                         appMenu.visualParent = appItem; appMenu.open(x, y); }
                        }
                    }
                }

                ListView {
                    id: found
                    visible: search.text !== ""
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.leftMargin: root.pad
                    Layout.rightMargin: root.pad
                    clip: true
                    model: root.results
                    delegate: AppRow {
                        width: found.width
                        highlighted: index === 0
                        onOpenRequested: root.open(root.results, index)
                        onMenuRequested: (x, y) => {}
                    }
                }

                // Foot: the user and the power menu.
                Rectangle {
                    Layout.fillWidth: true
                    Layout.preferredHeight: Kirigami.Units.gridUnit * 3.5
                    color: Qt.alpha(Kirigami.Theme.textColor, 0.05)
                    Kirigami.Separator { anchors { left: parent.left; right: parent.right; top: parent.top } }
                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: root.pad + Kirigami.Units.gridUnit
                        anchors.rightMargin: root.pad + Kirigami.Units.gridUnit
                        spacing: Kirigami.Units.largeSpacing
                        KirigamiComponents.Avatar {
                            Layout.preferredWidth: 32
                            Layout.preferredHeight: 32
                            name: kuser.fullName || kuser.loginName
                            source: kuser.faceIconUrl
                        }
                        PC3.Label {
                            text: kuser.fullName || kuser.loginName
                            elide: Text.ElideRight
                            Layout.fillWidth: true
                        }
                        PC3.ToolButton {
                            id: powerButton
                            icon.name: "system-shutdown"
                            display: PC3.AbstractButton.IconOnly
                            text: i18n("Power")
                            PC3.ToolTip.text: text
                            PC3.ToolTip.visible: hovered
                            onClicked: powerMenu.openRelative()
                        }
                    }
                }
            }
        }
    }

    // A pinned app: icon over a name of up to two lines.
    component Tile: MouseArea {
        id: tile
        required property int index
        required property var model
        signal openRequested()
        signal menuRequested(real x, real y)
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        onClicked: mouse => mouse.button === Qt.RightButton ? menuRequested(mouse.x, mouse.y) : openRequested()
        Rectangle {
            anchors.fill: parent
            anchors.margins: 2
            radius: 4
            color: Kirigami.Theme.textColor
            opacity: tile.containsMouse ? 0.08 : 0
        }
        ColumnLayout {
            anchors.fill: parent
            anchors.margins: Kirigami.Units.smallSpacing
            anchors.topMargin: Kirigami.Units.largeSpacing * 1.5
            spacing: Kirigami.Units.smallSpacing * 1.5
            Kirigami.Icon {
                Layout.alignment: Qt.AlignHCenter
                Layout.preferredWidth: 32
                Layout.preferredHeight: 32
                source: tile.model.decoration
            }
            PC3.Label {
                Layout.fillWidth: true
                Layout.fillHeight: true
                text: tile.model.display
                font: Kirigami.Theme.smallFont
                horizontalAlignment: Text.AlignHCenter
                verticalAlignment: Text.AlignTop
                wrapMode: Text.Wrap
                maximumLineCount: 2
                elide: Text.ElideRight
            }
        }
    }

    // An app in All apps or a search result: icon and name on one line.
    component AppRow: MouseArea {
        id: row
        required property int index
        required property var model
        property bool highlighted: false
        signal openRequested()
        signal menuRequested(real x, real y)
        height: Kirigami.Units.gridUnit * 2.2
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        onClicked: mouse => mouse.button === Qt.RightButton ? menuRequested(mouse.x, mouse.y) : openRequested()
        Rectangle {
            anchors.fill: parent
            radius: 4
            color: row.highlighted ? Kirigami.Theme.highlightColor : Kirigami.Theme.textColor
            opacity: row.highlighted ? 0.25 : row.containsMouse ? 0.08 : 0
        }
        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: Kirigami.Units.largeSpacing
            anchors.rightMargin: Kirigami.Units.largeSpacing
            spacing: Kirigami.Units.largeSpacing
            Kirigami.Icon {
                Layout.preferredWidth: Kirigami.Units.iconSizes.smallMedium
                Layout.preferredHeight: Kirigami.Units.iconSizes.smallMedium
                source: row.model.decoration
            }
            PC3.Label {
                Layout.fillWidth: true
                text: row.model.display
                elide: Text.ElideRight
            }
        }
    }

    // A category in All apps: icon and name, the chosen one highlighted.
    component CategoryRow: MouseArea {
        id: cat
        required property int index
        required property var modelData
        property bool selected: false
        height: Kirigami.Units.gridUnit * 2
        hoverEnabled: true
        Rectangle {
            anchors.fill: parent
            radius: 4
            color: cat.selected ? Kirigami.Theme.highlightColor : Kirigami.Theme.textColor
            opacity: cat.selected ? 0.25 : cat.containsMouse ? 0.08 : 0
        }
        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: Kirigami.Units.largeSpacing
            anchors.rightMargin: Kirigami.Units.smallSpacing
            spacing: Kirigami.Units.largeSpacing
            Kirigami.Icon {
                Layout.preferredWidth: Kirigami.Units.iconSizes.small
                Layout.preferredHeight: Kirigami.Units.iconSizes.small
                source: cat.modelData.icon
            }
            PC3.Label {
                Layout.fillWidth: true
                text: cat.modelData.name
                font.bold: cat.selected
                elide: Text.ElideRight
            }
        }
    }

    // A category chip: a pill with its name, the chosen one highlighted.
    component Chip: MouseArea {
        id: chipItem
        required property var modelData
        readonly property bool selected: root.chip === modelData.id
        implicitWidth: chipLabel.implicitWidth + Kirigami.Units.largeSpacing * 3
        implicitHeight: chipLabel.implicitHeight + Kirigami.Units.smallSpacing * 2.5
        hoverEnabled: true
        onClicked: { root.chip = modelData.id; chipGrid.positionViewAtBeginning(); }
        Rectangle {
            anchors.fill: parent
            radius: height / 2
            color: chipItem.selected ? Kirigami.Theme.highlightColor : Kirigami.Theme.textColor
            opacity: chipItem.selected ? 0.25 : chipItem.containsMouse ? 0.12 : 0.06
        }
        PC3.Label {
            id: chipLabel
            anchors.centerIn: parent
            text: i18n(chipItem.modelData.label)
            font.bold: chipItem.selected
        }
    }

    // A recent file: a small icon over its name.
    component FileTile: MouseArea {
        id: file
        required property int index
        required property var model
        signal openRequested()
        hoverEnabled: true
        onClicked: openRequested()
        PC3.ToolTip.text: file.model.description || file.model.display
        PC3.ToolTip.visible: containsMouse
        PC3.ToolTip.delay: Kirigami.Units.toolTipDelay
        Rectangle {
            anchors.fill: parent
            anchors.margins: 2
            radius: 4
            color: Kirigami.Theme.textColor
            opacity: file.containsMouse ? 0.08 : 0
        }
        ColumnLayout {
            anchors.fill: parent
            anchors.margins: Kirigami.Units.smallSpacing
            anchors.topMargin: Kirigami.Units.largeSpacing
            spacing: Kirigami.Units.smallSpacing
            Kirigami.Icon {
                Layout.alignment: Qt.AlignHCenter
                Layout.preferredWidth: Kirigami.Units.iconSizes.medium
                Layout.preferredHeight: Kirigami.Units.iconSizes.medium
                source: file.model.decoration
            }
            PC3.Label {
                Layout.fillWidth: true
                text: file.model.display
                font: Kirigami.Theme.smallFont
                horizontalAlignment: Text.AlignHCenter
                elide: Text.ElideMiddle
            }
        }
    }

    // A recently used app or document: icon, then the name over what it is.
    component RecentTile: MouseArea {
        id: recent
        required property int index
        required property var model
        signal openRequested()
        hoverEnabled: true
        onClicked: openRequested()
        Rectangle {
            anchors.fill: parent
            anchors.margins: 2
            radius: 4
            color: Kirigami.Theme.textColor
            opacity: recent.containsMouse ? 0.08 : 0
        }
        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: Kirigami.Units.largeSpacing
            anchors.rightMargin: Kirigami.Units.largeSpacing
            spacing: Kirigami.Units.largeSpacing
            Kirigami.Icon {
                Layout.preferredWidth: Kirigami.Units.iconSizes.medium
                Layout.preferredHeight: Kirigami.Units.iconSizes.medium
                source: recent.model.decoration
            }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 0
                PC3.Label {
                    Layout.fillWidth: true
                    text: recent.model.display
                    elide: Text.ElideRight
                }
                PC3.Label {
                    Layout.fillWidth: true
                    visible: text !== ""
                    text: recent.model.description || ""
                    font: Kirigami.Theme.smallFont
                    opacity: 0.7
                    elide: Text.ElideMiddle
                }
            }
        }
    }

    PlasmaExtras.Menu {
        id: pinnedMenu
        property int row: -1
        property string favoriteId: ""
        PlasmaExtras.MenuItem {
            text: i18n("Open")
            icon: "system-run"
            onClicked: root.open(root.favourites, pinnedMenu.row)
        }
        PlasmaExtras.MenuItem {
            text: i18n("Unpin from Start")
            icon: "window-unpin"
            onClicked: root.favourites.removeFavorite(pinnedMenu.favoriteId)
        }
    }
    PlasmaExtras.Menu {
        id: appMenu
        property string favoriteId: ""
        PlasmaExtras.MenuItem {
            text: i18n("Pin to Start")
            icon: "window-pin"
            enabled: appMenu.favoriteId !== "" && !root.favourites.isFavorite(appMenu.favoriteId)
            onClicked: root.favourites.addFavorite(appMenu.favoriteId, -1)
        }
    }
    PlasmaExtras.Menu {
        id: powerMenu
        visualParent: powerButton
        placement: PlasmaExtras.Menu.TopPosedRightAlignedPopup
        PlasmaExtras.MenuItem { text: i18n("Sleep"); icon: "system-suspend"; onClicked: root.leave("suspend") }
        PlasmaExtras.MenuItem { text: i18n("Restart"); icon: "system-reboot"; onClicked: root.leave("reboot") }
        PlasmaExtras.MenuItem { text: i18n("Shut down"); icon: "system-shutdown"; onClicked: root.leave("shutdown") }
        PlasmaExtras.MenuItem { text: i18n("Log out"); icon: "system-log-out"; onClicked: root.leave("logout") }
        PlasmaExtras.MenuItem { text: i18n("Lock"); icon: "system-lock-screen"; onClicked: root.leave("lock-screen") }
    }
}
