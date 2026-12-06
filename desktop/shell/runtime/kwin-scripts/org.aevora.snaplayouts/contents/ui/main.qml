// Aevora Snap Layouts (D10) and Snap Assist (D11), a declarative KWin script.
// Drag a window by its title bar towards the top middle of a screen: a row of layouts
// appears below the top edge. Release over a zone of a layout to place the window there.
// Snap assist then offers the other open windows for each zone still free; pick one to
// place it, or press Escape or click elsewhere to stop. Dragging to the very top edge still
// maximises (KWin's own ElectricBorderMaximize): the picker never shows in that band.
// Geometry lives in ../code/layouts.js (unit-tested with node). Original Aevora work,
// GPL-2.0-or-later.
import QtQuick
import org.kde.kwin
import "../code/layouts.js" as Layouts

Item {
    id: root

    // Drag in progress (D10).
    property var dragWindow: null
    property var dragOutput: null
    property rect dragArea: Qt.rect(0, 0, 0, 0)
    property bool pickerShown: false
    property int hoverLayout: -1
    property int hoverZone: -1

    // Snap assist in progress (D11).
    property int assistLayout: -1
    property rect assistArea: Qt.rect(0, 0, 0, 0)
    property var assistPlaced: []        // windows already placed in this layout
    property var assistFilled: []        // zone indices already filled
    property int assistZone: -1          // zone being offered now, -1 when assist is closed
    property var assistWindows: []       // candidates for assistZone

    function plainRect(r) {
        return { x: r.x, y: r.y, width: r.width, height: r.height };
    }

    function workArea(output) {
        return plainRect(Workspace.clientArea(Workspace.MaximizeArea, output, Workspace.currentDesktop));
    }

    function onCurrentDesktop(w) {
        return w.onAllDesktops || w.desktops.indexOf(Workspace.currentDesktop) >= 0;
    }

    function place(w, rect) {
        if (w.fullScreen) w.fullScreen = false;
        if (w.maximizeMode !== 0) w.setMaximize(false, false);
        if (w.minimized) w.minimized = false;
        w.frameGeometry = Qt.rect(rect.x, rect.y, rect.width, rect.height);
    }

    // --- Layout picker while a window is dragged -------------------------------------
    function track(w) {
        w.interactiveMoveResizeStarted.connect(() => dragStarted(w));
        w.interactiveMoveResizeStepped.connect(() => dragStepped(w));
        w.interactiveMoveResizeFinished.connect(() => dragFinished(w));
    }

    function dragStarted(w) {
        if (!w.move || !w.normalWindow || !w.moveable || !w.resizeable) return;
        closeAssist();
        dragWindow = w;
        dragStepped(w);
    }

    function dragStepped(w) {
        if (w !== dragWindow) return;
        const p = Workspace.cursorPos;
        const output = Workspace.screenAt(p);
        if (output !== dragOutput) {
            dragOutput = output;
            pickerShown = false;
        }
        const area = workArea(output);
        dragArea = Qt.rect(area.x, area.y, area.width, area.height);
        pickerShown = Layouts.pickerVisible(area, { x: p.x, y: p.y }, pickerShown);
        const hit = pickerShown ? Layouts.pickerHit(area, { x: p.x, y: p.y }) : null;
        hoverLayout = hit ? hit.layout : -1;
        hoverZone = hit ? hit.zone : -1;
    }

    function dragFinished(w) {
        if (w !== dragWindow) return;
        const layout = hoverLayout, zone = hoverZone, area = plainRect(dragArea);
        dragWindow = null;
        dragOutput = null;
        pickerShown = false;
        hoverLayout = -1;
        hoverZone = -1;
        if (layout < 0 || zone < 0) return;
        place(w, Layouts.layoutRects(area, Layouts.LAYOUTS[layout])[zone]);
        startAssist(w, layout, zone, area);
    }

    // --- Snap assist -----------------------------------------------------------------
    function startAssist(w, layout, zone, area) {
        assistLayout = layout;
        assistArea = Qt.rect(area.x, area.y, area.width, area.height);
        assistPlaced = [w];
        assistFilled = [zone];
        nextAssistZone();
    }

    // Offer the next free zone, or close when every zone is filled or nothing is left to offer.
    function nextAssistZone() {
        if (assistLayout < 0) return;
        const free = Layouts.remainingZones(assistLayout, assistFilled);
        const candidates = Layouts.assistCandidates(Array.from(Workspace.stackingOrder), assistPlaced, onCurrentDesktop);
        if (free.length === 0 || candidates.length === 0) {
            closeAssist();
            return;
        }
        assistWindows = candidates;
        assistZone = free[0];
    }

    function assistPick(w) {
        if (assistZone < 0) return;
        const rect = Layouts.layoutRects(plainRect(assistArea), Layouts.LAYOUTS[assistLayout])[assistZone];
        place(w, rect);  // raised and focused when the offer ends, so the offer keeps focus now
        assistPlaced = assistPlaced.concat([w]);
        assistFilled = assistFilled.concat([assistZone]);
        nextAssistZone();
    }

    // Close the offer. Every window placed in the layout is raised, the last one focused.
    function closeAssist() {
        const was = assistZone >= 0;
        const placed = assistPlaced;
        assistZone = -1;  // hides the offer first, so losing focus below does not re-enter
        assistWindows = [];
        assistLayout = -1;
        assistPlaced = [];
        assistFilled = [];
        if (!was) return;
        for (const w of placed) {
            if (!w.deleted) Workspace.activeWindow = w;
        }
    }

    Connections {
        target: Workspace
        function onWindowAdded(w) { root.track(w); }
        function onWindowRemoved(w) {
            if (w === root.dragWindow) {
                root.dragWindow = null;
                root.pickerShown = false;
            }
            if (root.assistZone >= 0) root.nextAssistZone();
        }
        function onCurrentDesktopChanged() { root.closeAssist(); }
    }

    Component.onCompleted: {
        const windows = Workspace.stackingOrder;
        for (let i = 0; i < windows.length; ++i) track(windows[i]);
    }

    Picker {
        visible: root.pickerShown
        area: root.dragArea
        hoverLayout: root.hoverLayout
        hoverZone: root.hoverZone
    }

    Assist {
        visible: root.assistZone >= 0
        area: root.assistArea
        layout: root.assistLayout
        zone: root.assistZone
        windows: root.assistWindows
        onPicked: (w) => root.assistPick(w)
        onDismissed: root.closeAssist()
    }
}
