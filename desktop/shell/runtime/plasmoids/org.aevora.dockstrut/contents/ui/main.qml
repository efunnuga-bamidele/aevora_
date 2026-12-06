// Aevora Dock Space (Release eight, Dele 6 Dec): the room windows keep clear of the Aevora Dock.
//
// The dock's panel is as tall as its magnified icons (130 px), and Plasma kept maximised windows
// above the whole of it: a wide empty band between a window and the resting dock (R8-3). Now the
// dock's panel lets windows go below it and reserves nothing, and this widget sits alone in a
// thin second panel (magnify.js strutThickness: the resting dock plus a small gap) that Plasma
// does keep windows clear of. An empty panel reserves nothing, hence a widget: a pixel wide,
// drawing nothing, and switching its panel's background off as the dock does with its own, so
// the strut panel is invisible. Original Aevora work.
import QtQuick
import QtQuick.Layouts
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore

PlasmoidItem {
    id: root

    preferredRepresentation: fullRepresentation
    Layout.minimumWidth: 1
    Layout.preferredWidth: 1
    Layout.maximumWidth: 1
    Layout.fillHeight: true
    Plasmoid.backgroundHints: PlasmaCore.Types.NoBackground

    // The panel's own background goes while this widget is in a panel, and comes back when the
    // widget is removed (libplasma emits destroyedChanged(true) while it is still alive).
    readonly property bool inPanel: Plasmoid.formFactor === PlasmaCore.Types.Horizontal
                                    || Plasmoid.formFactor === PlasmaCore.Types.Vertical
    property bool removed: false
    readonly property bool clearsPanel: inPanel && !removed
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
    }
    onClearsPanelChanged: syncPanelBackground()
    Connections {
        target: Plasmoid
        function onDestroyedChanged(destroyed) { root.removed = destroyed; }
        function onContainmentChanged() { root.syncPanelBackground(); }
    }
    Component.onCompleted: syncPanelBackground()
    Component.onDestruction: {
        try {
            if (clearedPanel) clearedPanel.backgroundHints = clearedPanelHints;
        } catch (e) {
        }
        clearedPanel = null;
    }

    fullRepresentation: Item {
        Layout.minimumWidth: 1
        Layout.preferredWidth: 1
        Layout.maximumWidth: 1
        Layout.fillHeight: true
    }
}
