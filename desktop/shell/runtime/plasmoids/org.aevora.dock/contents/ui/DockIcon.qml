// One icon of the Aevora Dock: the icon (magnified and bouncing), the running dot and the name
// label above it. Where it sits and how large it is come from the dock (magnify.js); this item
// draws it and reports clicks and drags (the dock reorders, reorder.js). Original Aevora work.
import QtQuick
import org.kde.plasma.core as PlasmaCore
import org.kde.kirigami as Kirigami

import "../code/magnify.js" as Magnify
import "../code/dock.js" as Dock

Item {
    id: icon

    property var opts                  // magnify.js options of the dock
    property real slotWidth            // magnified slot width
    property real zoomScale: 1         // icon size relative to opts.iconSize
    property var source
    property string label
    property bool running: false       // has windows: dot below
    property int windowCount: 1        // open windows: one dot each, up to three
    property bool starting: false      // starting up: faded dot
    property bool launching: false     // bounce until the window appears (faded dot with reduced motion)
    property bool attention: false     // demands attention: bounce a few times
    property bool hovered: false
    property bool reducedMotion: false
    property bool draggable: true       // the trash is not
    property bool plate: false          // a stack: a faint rounded plate behind the pale folder glyph
    property bool dragging: false      // this icon follows the pointer (set by the dock)

    signal activated()
    signal middleClicked()
    signal contextMenuRequested()
    // Drag to reorder: x is the pointer in the dock's coordinates (this item's parent).
    signal dragStarted(real x)
    signal dragMoved(real x)
    signal dropped()
    signal dragCanceled()
    // The dock gave up this drag (Escape): the rest of the press neither moves nor drops.
    function cancelDrag() { pointer.canceled = true; }

    width: slotWidth
    height: parent ? parent.height : 0

    // Bounce: half a resting icon high, up with ease-out and down with ease-in, like macOS. None
    // with reduced motion; never faster than dock.js MIN_HOP.
    readonly property real bounceHeight: opts.iconSize * 0.5
    readonly property int hopDuration: Dock.hopDuration(Kirigami.Units.longDuration)
    readonly property bool canBounce: hopDuration > 0 && !reducedMotion
    property real hop: 0
    readonly property bool bouncing: launchBounce.running || attentionBounce.running
    property real squeeze: bouncing ? 1 : 0
    Behavior on squeeze {
        NumberAnimation { duration: Kirigami.Units.shortDuration; easing.type: Easing.OutCubic }
    }
    readonly property real effectiveScale: {
        const cap = Magnify.bounceScale(zoomScale, bounceHeight, height, opts);
        return zoomScale - (zoomScale - cap) * squeeze;
    }
    readonly property real iconBottom: height - opts.padBottom

    SequentialAnimation {
        id: launchBounce
        loops: Animation.Infinite
        alwaysRunToEnd: true
        running: icon.launching && icon.canBounce
        NumberAnimation { target: icon; property: "hop"; from: 0; to: 1; duration: icon.hopDuration * 0.45; easing.type: Easing.OutQuad }
        NumberAnimation { target: icon; property: "hop"; from: 1; to: 0; duration: icon.hopDuration * 0.45; easing.type: Easing.InQuad }
        PauseAnimation { duration: icon.hopDuration * 0.1 }
    }
    SequentialAnimation {
        id: attentionBounce
        loops: 3
        alwaysRunToEnd: true
        NumberAnimation { target: icon; property: "hop"; from: 0; to: 1; duration: icon.hopDuration * 0.45; easing.type: Easing.OutQuad }
        NumberAnimation { target: icon; property: "hop"; from: 1; to: 0; duration: icon.hopDuration * 0.45; easing.type: Easing.InQuad }
        PauseAnimation { duration: icon.hopDuration * 0.25 }
    }
    onAttentionChanged: {
        if (attention && !launching && canBounce) attentionBounce.restart();
    }

    // R22: a stack's folder glyph is pale; a faint theme-coloured plate gives it the weight of an app icon.
    Rectangle {
        visible: icon.plate
        width: image.width * 0.9
        height: width
        x: image.x + (image.width - width) / 2
        y: image.y + (image.height - height) / 2
        radius: width * 0.22
        color: Kirigami.Theme.textColor
        opacity: 0.12
    }

    Kirigami.Icon {
        id: image
        source: icon.source
        roundToIconSize: false
        width: icon.opts.iconSize * icon.effectiveScale
        height: width
        x: (icon.width - width) / 2
        y: icon.iconBottom - height - icon.hop * icon.bounceHeight
        opacity: pointer.pressed && !icon.dragging ? 0.7 : 1
    }

    // One dot per open window, up to three (dock.js dotCount), so an app with several windows shows it.
    Row {
        id: dots
        visible: icon.running || icon.starting || icon.launching
        spacing: 3
        x: (icon.width - width) / 2
        y: icon.height - icon.opts.padBottom / 2 - height / 2
        // Faded while the app starts; no pulse, so it is also the reduced-motion launch sign.
        opacity: icon.running ? 0.85 : 0.4
        Behavior on opacity { NumberAnimation { duration: Kirigami.Units.shortDuration } }
        Repeater {
            model: icon.running ? Dock.dotCount(icon.windowCount) : 1
            Rectangle {
                width: 5
                height: 5
                radius: 2.5
                color: Kirigami.Theme.textColor
            }
        }
    }

    // macOS shows the app's name above the icon under the pointer. Plasma's tooltip window sits
    // right above this strip at the top of the dock panel, so it needs no room inside the panel.
    PlasmaCore.ToolTipArea {
        id: tip
        x: 0
        y: 0
        width: icon.width
        height: 1
        mainText: icon.label
        timeout: -1
        location: PlasmaCore.Types.BottomEdge
    }
    onHoveredChanged: {
        if (hovered && label !== "") tip.showToolTip();
        else tip.hideImmediately();
    }

    MouseArea {
        id: pointer
        x: 0
        y: image.y
        width: icon.width
        height: icon.height - y
        acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
        Accessible.role: Accessible.Button
        Accessible.name: icon.label
        // A left press that moves past the system's drag distance is a drag, not a click; the
        // dock may cancel it (Escape), and then the release does nothing.
        property real pressX: 0
        property bool dragged: false
        property bool canceled: false
        preventStealing: dragged
        function dockX(mouse) { return pointer.mapToItem(icon.parent, mouse.x, mouse.y).x; }
        onPressed: mouse => {
            tip.hideImmediately();
            pressX = mouse.x;
            dragged = false;
            canceled = false;
        }
        onPositionChanged: mouse => {
            if (!icon.draggable || canceled || !(pressedButtons & Qt.LeftButton)) return;
            if (!dragged) {
                if (Math.abs(mouse.x - pressX) < Application.styleHints.startDragDistance) return;
                dragged = true;
                icon.dragStarted(dockX(mouse));
            } else {
                icon.dragMoved(dockX(mouse));
            }
        }
        onReleased: mouse => {
            if (dragged && !canceled && mouse.button === Qt.LeftButton) icon.dropped();
        }
        // The press was taken away (another grab, the window lost it): the drag is given up.
        onCanceled: {
            if (dragged && !canceled) icon.dragCanceled();
            canceled = true;
        }
        onClicked: mouse => {
            if (pointer.dragged) return;
            if (mouse.button === Qt.RightButton) icon.contextMenuRequested();
            else if (mouse.button === Qt.MiddleButton) icon.middleClicked();
            else icon.activated();
        }
    }
}
