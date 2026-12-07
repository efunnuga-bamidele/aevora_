// Aevora Start: the Eleven taskbar's Start menu. The Aevora mark in the taskbar opens a panel
// centred on the screen just above the taskbar: a search field, the pinned apps (the launcher
// favourites Kickoff and Kicker share) as a grid, an alphabetical All apps list, and the user with
// the power menu at the foot. Apps, search and session actions come from Kicker's models, as in
// Kickoff. Original Aevora work.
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

PlasmoidItem {
    id: root

    property bool showAll: false
    property var appsModel: null                 // Kicker's "All applications" model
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
    Kicker.SystemModel {
        id: systemModel
        favoritesModel: rootModel.systemFavoritesModel
    }
    KCoreAddons.KUser { id: kuser }

    function findAllApps() {
        for (let i = 0; i < rootModel.count; ++i) {
            const m = rootModel.modelForRow(i);
            if (m && m.description === "KICKER_ALL_MODEL") { appsModel = m; return; }
        }
    }
    function open(model, row) {
        model.trigger(row, "", null);
        menu.visible = false;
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

                // Heading row: "Pinned" with All apps, or "All apps" with Back.
                RowLayout {
                    visible: search.text === ""
                    Layout.fillWidth: true
                    Layout.leftMargin: root.pad + Kirigami.Units.smallSpacing
                    Layout.rightMargin: root.pad
                    Kirigami.Heading {
                        level: 4
                        text: root.showAll ? i18n("All apps") : i18n("Pinned")
                        Layout.fillWidth: true
                    }
                    PC3.Button {
                        text: root.showAll ? i18nc("back to the pinned apps", "‹ Back") : i18n("All apps ›")
                        onClicked: root.showAll = !root.showAll
                    }
                }

                GridView {
                    id: pinned
                    visible: search.text === "" && !root.showAll
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.margins: root.pad
                    Layout.topMargin: Kirigami.Units.largeSpacing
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

                ListView {
                    id: allApps
                    visible: search.text === "" && root.showAll
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.margins: root.pad
                    Layout.topMargin: Kirigami.Units.largeSpacing
                    clip: true
                    model: root.showAll ? root.appsModel : null
                    section.property: "group"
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
                        onOpenRequested: root.open(root.appsModel, index)
                        onMenuRequested: (x, y) => { appMenu.favoriteId = model.favoriteId;
                                                     appMenu.visualParent = appItem; appMenu.open(x, y); }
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
