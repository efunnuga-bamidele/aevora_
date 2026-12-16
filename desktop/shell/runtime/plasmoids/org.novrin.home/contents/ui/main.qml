// Novrin Home: the desktop counterpart of the Novrin tablet Home (Novrin-TabS9FE, NovrinHome.kt).
// A greeting with the time, one search box for apps that can also hand the question to ECHO,
// the named workspaces, favourite apps, all apps, and the session buttons. Opens from the
// Novrin mark in the top bar or the Meta key. The commands live in novrin-home.
// Original Novrin work.
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls as QQC2
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.components as PlasmaComponents3
import org.kde.plasma.plasma5support as P5Support
import org.kde.kirigami as Kirigami
import org.kde.taskmanager as TaskManager

PlasmoidItem {
    id: root

    property string userName: ""
    property string echoKind: "missing"   // native or missing
    property var apps: []                  // { id, name, icon, fav }, sorted by name
    property var favouriteIds: []          // in the user's order
    property string query: ""
    property bool showAll: false
    property date now: new Date()
    // The Server edition has no ECHO: build.sh sets this to true in Server's copy (no ECHO card).
    readonly property bool novrinServer: false

    readonly property var favouriteApps: {
        const byId = {};
        for (const a of apps) byId[a.id] = a;
        return favouriteIds.map(id => byId[id]).filter(a => a !== undefined);
    }
    // Starter questions on the ECHO card.
    readonly property var echoPrompts: [i18n("Plan my day"), i18n("Explain an error message"),
                                        i18n("Draft a reply"), i18n("Summarise a document")]
    // Names that start with the query (or have a word that does) come first. The short id
    // ("konsole" in org.kde.konsole.desktop) also counts; the rest of the id does not.
    readonly property var results: {
        const q = query.trim().toLowerCase();
        if (q === "") return apps;
        const first = [], rest = [];
        for (const a of apps) {
            const n = a.name.toLowerCase();
            if (n.startsWith(q) || n.split(/\s+/).some(w => w.startsWith(q))) first.push(a);
            else if (n.includes(q) || a.id.toLowerCase().replace(/\.desktop$/, "").split(".").pop().includes(q)) rest.push(a);
        }
        return first.concat(rest);
    }

    switchWidth: Kirigami.Units.gridUnit * 30
    switchHeight: Kirigami.Units.gridUnit * 24
    Plasmoid.icon: "novrin-launcher-symbolic"
    toolTipMainText: i18n("Home")
    toolTipSubText: root.novrinServer ? i18n("Apps and workspaces") : i18n("Apps, workspaces and ECHO")

    TaskManager.VirtualDesktopInfo { id: desktops }
    // VirtualDesktopInfo.requestActivate is not Q_INVOKABLE (plasma-workspace 6.8) and the Pager's
    // QML module is private to its applet plugin, so switching goes through KWin's D-Bus property:
    // `novrin-quick desktop <id>` (R8-2). The id comes from VirtualDesktopInfo, never from the user.
    function switchTo(index) {
        const id = desktops.desktopIds[index];
        if (id) root.run("novrin-quick desktop " + id);
    }

    P5Support.DataSource {
        id: shell
        engine: "executable"
        onNewData: (source, data) => {
            const out = data["stdout"] || "";
            if (source === "novrin-home info") root.readInfo(out);
            else if (source === "novrin-home apps") root.readApps(out);
            else if (source === "novrin-home favourites") root.favouriteIds = out.split("\n").filter(l => l !== "");
            else if (source.startsWith("novrin-home favourite ")) Qt.callLater(root.refreshFavourites);
            disconnectSource(source);
        }
    }

    // Single-quote a value for the shell that runs these commands.
    function sq(text) { return "'" + String(text).replace(/'/g, "'\\''") + "'"; }
    function run(command) { shell.connectSource(command); }
    function refreshFavourites() { run("novrin-home favourites"); }
    function refresh() {
        run("novrin-home info");
        run("novrin-home apps");
        refreshFavourites();
    }
    function readInfo(text) {
        for (const line of text.split("\n")) {
            const at = line.indexOf("=");
            if (at < 0) continue;
            const key = line.slice(0, at), value = line.slice(at + 1);
            if (key === "name") userName = value;
            else if (key === "echo") echoKind = value;
        }
    }
    function readApps(text) {
        const list = [];
        for (const line of text.split("\n")) {
            const f = line.split("\t");
            if (f.length === 4) list.push({ id: f[0], name: f[1], icon: f[2], fav: f[3] === "1" });
        }
        apps = list;
    }
    function launch(id) { run("novrin-home launch " + sq(id)); root.expanded = false; }
    function ask(question) { run("novrin-home ask " + sq(question)); root.expanded = false; }
    function power(action) { run("novrin-home power " + action); root.expanded = false; }
    function toggleFavourite(app) {
        const on = favouriteIds.indexOf(app.id) >= 0;
        run("novrin-home favourite " + (on ? "remove " : "add ") + sq(app.id));
    }
    function greeting() {
        const h = now.getHours();
        const g = h >= 5 && h < 12 ? i18n("Good morning") : h >= 12 && h < 18 ? i18n("Good afternoon") : i18n("Good evening");
        return userName === "" ? g : i18nc("greeting, first name", "%1, %2", g, userName);
    }

    onExpandedChanged: function() {
        if (root.expanded) {
            now = new Date();
            query = "";
            showAll = false;
            refresh();
        }
    }
    Component.onCompleted: refresh()

    Timer {
        interval: 15000
        running: root.expanded
        repeat: true
        onTriggered: root.now = new Date()
    }

    compactRepresentation: MouseArea {
        id: button
        Layout.minimumWidth: Kirigami.Units.iconSizes.smallMedium + Kirigami.Units.smallSpacing * 4
        hoverEnabled: true
        activeFocusOnTab: true
        Accessible.role: Accessible.Button
        Accessible.name: i18n("Home")
        onClicked: root.expanded = !root.expanded
        Keys.onPressed: event => {
            if (event.key === Qt.Key_Space || event.key === Qt.Key_Return) { root.expanded = !root.expanded; event.accepted = true; }
        }
        Rectangle {
            anchors.centerIn: parent
            width: parent.width
            height: Math.min(parent.height - 4, Kirigami.Units.gridUnit * 1.4)
            radius: height / 2
            color: root.expanded ? Qt.alpha(Kirigami.Theme.highlightColor, 0.9)
                 : button.containsMouse ? Qt.alpha(Kirigami.Theme.textColor, 0.12) : "transparent"
            border.width: button.activeFocus ? 2 : 0
            border.color: Kirigami.Theme.focusColor
            Kirigami.Icon {
                anchors.centerIn: parent
                width: Kirigami.Units.iconSizes.small; height: width
                source: Plasmoid.icon
                color: root.expanded ? Kirigami.Theme.highlightedTextColor : Kirigami.Theme.textColor
                isMask: true
            }
        }
    }

    // A rounded card with a title and an optional action on the right.
    component Card: Rectangle {
        id: card
        default property alias content: body.data
        property string title
        property string action
        signal actionTriggered()
        radius: Kirigami.Units.gridUnit * 0.9
        color: Qt.alpha(Kirigami.Theme.textColor, 0.06)
        border.width: 1
        border.color: Qt.alpha(Kirigami.Theme.textColor, 0.10)
        implicitHeight: column.implicitHeight + Kirigami.Units.largeSpacing * 3
        clip: true  // nothing inside a card may spill over the next one (H18)
        ColumnLayout {
            id: column
            anchors.fill: parent
            anchors.margins: Kirigami.Units.largeSpacing * 1.5
            spacing: Kirigami.Units.smallSpacing
            RowLayout {
                Layout.fillWidth: true
                Text {
                    text: card.title
                    color: Kirigami.Theme.textColor
                    font.weight: Font.DemiBold
                    Layout.fillWidth: true
                }
                PlasmaComponents3.ToolButton {
                    visible: card.action !== ""
                    text: card.action
                    onClicked: card.actionTriggered()
                }
            }
            ColumnLayout {
                id: body
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: Kirigami.Units.smallSpacing
            }
        }
    }

    // A grid of apps: click opens, right-click adds to or removes from Favourites.
    component AppGrid: GridView {
        id: grid
        property int tile: Kirigami.Units.gridUnit * 6
        clip: true
        cellWidth: Math.floor(width / Math.max(1, Math.floor(width / tile)))
        cellHeight: Kirigami.Units.gridUnit * 5.4
        keyNavigationEnabled: true
        boundsBehavior: Flickable.StopAtBounds
        currentIndex: -1
        QQC2.ScrollBar.vertical: QQC2.ScrollBar { }
        Keys.onReturnPressed: if (currentIndex >= 0) root.launch(model[currentIndex].id)
        Keys.onEnterPressed: if (currentIndex >= 0) root.launch(model[currentIndex].id)
        Keys.onMenuPressed: if (currentIndex >= 0) root.toggleFavourite(model[currentIndex])
        onActiveFocusChanged: if (activeFocus && currentIndex < 0 && count > 0) currentIndex = 0
        delegate: Item {
            id: tile
            required property var modelData
            required property int index
            width: grid.cellWidth
            height: grid.cellHeight
            Accessible.role: Accessible.Button
            Accessible.name: modelData.name
            Rectangle {
                anchors.fill: parent
                anchors.margins: 2
                radius: Kirigami.Units.gridUnit * 0.6
                color: hover.containsMouse || (grid.activeFocus && grid.currentIndex === tile.index)
                       ? Qt.alpha(Kirigami.Theme.highlightColor, 0.18) : "transparent"
                Behavior on color { ColorAnimation { duration: Kirigami.Units.shortDuration } }
            }
            Column {
                anchors.centerIn: parent
                width: parent.width - Kirigami.Units.smallSpacing * 2
                spacing: Kirigami.Units.smallSpacing
                Kirigami.Icon {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: Kirigami.Units.iconSizes.large; height: width
                    source: tile.modelData.icon
                    fallback: "application-x-executable"
                }
                Text {
                    width: parent.width
                    text: tile.modelData.name
                    color: Kirigami.Theme.textColor
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.Wrap
                    maximumLineCount: 2
                    elide: Text.ElideRight
                    font.pointSize: Kirigami.Theme.smallFont.pointSize
                }
            }
            MouseArea {
                id: hover
                anchors.fill: parent
                hoverEnabled: true
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                cursorShape: Qt.PointingHandCursor
                onClicked: mouse => {
                    if (mouse.button === Qt.RightButton) root.toggleFavourite(tile.modelData);
                    else root.launch(tile.modelData.id);
                }
            }
        }
    }

    fullRepresentation: Item {
        id: home
        readonly property bool browsing: root.query !== "" || root.showAll
        Layout.preferredWidth: Kirigami.Units.gridUnit * 44
        Layout.preferredHeight: Kirigami.Units.gridUnit * 36
        Layout.minimumWidth: Kirigami.Units.gridUnit * 30
        Layout.minimumHeight: Kirigami.Units.gridUnit * 24

        Connections {
            target: root
            function onExpandedChanged() {
                if (root.expanded) {
                    search.text = "";
                    Qt.callLater(() => search.forceActiveFocus());
                }
            }
        }

        ColumnLayout {
            anchors.fill: parent
            anchors.margins: Kirigami.Units.largeSpacing * 1.5
            spacing: Kirigami.Units.largeSpacing

            // Greeting and time
            RowLayout {
                Layout.fillWidth: true
                ColumnLayout {
                    spacing: 0
                    Layout.fillWidth: true
                    Text {
                        Layout.fillWidth: true
                        text: root.greeting()
                        color: Kirigami.Theme.textColor
                        font.pointSize: Kirigami.Theme.defaultFont.pointSize * 2
                        font.weight: Font.DemiBold
                        elide: Text.ElideRight
                    }
                    Text {
                        text: Qt.formatDate(root.now, "dddd d MMMM")
                        color: Qt.alpha(Kirigami.Theme.textColor, 0.65)
                    }
                }
                Text {
                    text: Qt.formatTime(root.now, Qt.locale().timeFormat(Locale.ShortFormat))
                    color: Kirigami.Theme.textColor
                    font.pointSize: Kirigami.Theme.defaultFont.pointSize * 2.4
                    font.weight: Font.Light
                }
            }

            // One box: find an app, or ask ECHO
            RowLayout {
                Layout.fillWidth: true
                spacing: Kirigami.Units.smallSpacing
                PlasmaComponents3.TextField {
                    id: search
                    Layout.fillWidth: true
                    placeholderText: root.novrinServer ? i18n("Search apps") : i18n("Search apps, or ask ECHO")
                    onTextChanged: root.query = text
                    onAccepted: {
                        if (root.query.trim() === "") return;
                        if (root.results.length > 0) root.launch(root.results[0].id);
                        else if (!root.novrinServer) root.ask(root.query.trim());
                    }
                    Keys.onDownPressed: (home.browsing ? resultGrid : favouriteGrid).forceActiveFocus()
                }
                Rectangle {
                    id: askButton
                    visible: !root.novrinServer
                    implicitHeight: search.implicitHeight
                    implicitWidth: askLabel.implicitWidth + Kirigami.Units.gridUnit * 1.6
                    radius: height / 2
                    color: askArea.containsMouse ? Qt.lighter(Kirigami.Theme.highlightColor, 1.1) : Kirigami.Theme.highlightColor
                    border.width: askFocus.activeFocus ? 2 : 0
                    border.color: Kirigami.Theme.focusColor
                    Text {
                        id: askLabel
                        anchors.centerIn: parent
                        text: i18n("Ask ECHO")
                        color: Kirigami.Theme.highlightedTextColor
                        font.weight: Font.DemiBold
                    }
                    FocusScope {
                        id: askFocus
                        anchors.fill: parent
                        activeFocusOnTab: true
                        Accessible.role: Accessible.Button
                        Accessible.name: askLabel.text
                        Keys.onPressed: event => {
                            if (event.key === Qt.Key_Space || event.key === Qt.Key_Return) { root.ask(root.query.trim()); event.accepted = true; }
                        }
                    }
                    MouseArea {
                        id: askArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.ask(root.query.trim())
                    }
                }
            }
            Text {
                visible: !root.novrinServer && root.echoKind === "missing" && home.browsing
                Layout.fillWidth: true
                text: i18n("ECHO isn't installed on this computer yet.")
                color: Qt.alpha(Kirigami.Theme.textColor, 0.6)
                font.pointSize: Kirigami.Theme.smallFont.pointSize
            }

            // Home: workspaces and favourites
            ColumnLayout {
                visible: !home.browsing
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: Kirigami.Units.largeSpacing

                Card {
                    Layout.fillWidth: true
                    title: i18n("Workspaces")
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Kirigami.Units.smallSpacing
                        Repeater {
                            model: desktops.numberOfDesktops
                            delegate: Rectangle {
                                id: space
                                required property int index
                                readonly property var desktopId: desktops.desktopIds[index]
                                readonly property bool current: desktopId === desktops.currentDesktop
                                Layout.fillWidth: true
                                implicitHeight: Kirigami.Units.gridUnit * 3.2
                                radius: Kirigami.Units.gridUnit * 0.6
                                color: current ? Kirigami.Theme.highlightColor
                                     : spaceArea.containsMouse ? Qt.alpha(Kirigami.Theme.textColor, 0.12)
                                     : Qt.alpha(Kirigami.Theme.textColor, 0.05)
                                border.width: spaceFocus.activeFocus ? 2 : 0
                                border.color: Kirigami.Theme.focusColor
                                Column {
                                    anchors.left: parent.left
                                    anchors.leftMargin: Kirigami.Units.largeSpacing
                                    anchors.verticalCenter: parent.verticalCenter
                                    Text {
                                        text: desktops.desktopNames[space.index] || (space.index + 1)
                                        color: space.current ? Kirigami.Theme.highlightedTextColor : Kirigami.Theme.textColor
                                        font.weight: Font.DemiBold
                                    }
                                    Text {
                                        text: space.current ? i18n("You're here") : i18n("Switch")
                                        color: Qt.alpha(space.current ? Kirigami.Theme.highlightedTextColor : Kirigami.Theme.textColor, 0.7)
                                        font.pointSize: Kirigami.Theme.smallFont.pointSize
                                    }
                                }
                                FocusScope {
                                    id: spaceFocus
                                    anchors.fill: parent
                                    activeFocusOnTab: true
                                    Accessible.role: Accessible.Button
                                    Accessible.name: desktops.desktopNames[space.index] || ""
                                    Keys.onPressed: event => {
                                        if (event.key === Qt.Key_Space || event.key === Qt.Key_Return) {
                                            root.switchTo(space.index); root.expanded = false; event.accepted = true;
                                        }
                                    }
                                }
                                MouseArea {
                                    id: spaceArea
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: { root.switchTo(space.index); root.expanded = false; }
                                }
                            }
                        }
                    }
                }

                Card {
                    Layout.fillWidth: true
                    title: i18n("Favourites")
                    action: i18n("All apps")
                    onActionTriggered: root.showAll = true
                    Text {
                        visible: root.favouriteApps.length === 0
                        Layout.fillWidth: true
                        text: i18n("Right-click any app in All apps to add it here.")
                        color: Qt.alpha(Kirigami.Theme.textColor, 0.6)
                        wrapMode: Text.Wrap
                    }
                    AppGrid {
                        id: favouriteGrid
                        readonly property int columns: Math.max(1, Math.floor(width / tile))
                        Layout.fillWidth: true
                        Layout.preferredHeight: cellHeight * Math.min(2, Math.max(1, Math.ceil(count / columns)))
                        visible: count > 0
                        model: root.favouriteApps
                    }
                }

                // ECHO: where it runs, and a few questions to start with.
                Card {
                    visible: !root.novrinServer
                    Layout.fillWidth: true
                    Layout.minimumHeight: implicitHeight
                    Layout.preferredHeight: implicitHeight
                    title: i18n("ECHO")
                    action: root.echoKind === "missing" ? "" : i18n("Open")
                    onActionTriggered: root.ask("")
                    Text {
                        Layout.fillWidth: true
                        text: root.echoKind === "native" ? i18n("Your offline assistant, running on this computer.")
                            : i18n("ECHO isn't installed on this computer yet.")
                        color: Qt.alpha(Kirigami.Theme.textColor, 0.65)
                        wrapMode: Text.Wrap
                    }
                    Flow {
                        Layout.fillWidth: true
                        Layout.preferredHeight: implicitHeight
                        visible: root.echoKind !== "missing"
                        spacing: Kirigami.Units.smallSpacing
                        Repeater {
                            model: root.echoPrompts
                            delegate: Rectangle {
                                id: chip
                                required property string modelData
                                width: chipLabel.implicitWidth + Kirigami.Units.gridUnit * 1.4
                                height: Kirigami.Units.gridUnit * 1.9
                                radius: height / 2
                                color: chipArea.containsMouse ? Qt.alpha(Kirigami.Theme.highlightColor, 0.22)
                                                              : Qt.alpha(Kirigami.Theme.highlightColor, 0.12)
                                border.width: chipFocus.activeFocus ? 2 : 1
                                border.color: chipFocus.activeFocus ? Kirigami.Theme.focusColor : Qt.alpha(Kirigami.Theme.highlightColor, 0.35)
                                Text {
                                    id: chipLabel
                                    anchors.centerIn: parent
                                    text: chip.modelData
                                    color: Kirigami.Theme.textColor
                                }
                                FocusScope {
                                    id: chipFocus
                                    anchors.fill: parent
                                    activeFocusOnTab: true
                                    Accessible.role: Accessible.Button
                                    Accessible.name: chip.modelData
                                    Keys.onPressed: event => {
                                        if (event.key === Qt.Key_Space || event.key === Qt.Key_Return) { root.ask(chip.modelData); event.accepted = true; }
                                    }
                                }
                                MouseArea {
                                    id: chipArea
                                    anchors.fill: parent
                                    hoverEnabled: true
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: root.ask(chip.modelData)
                                }
                            }
                        }
                    }
                    Item { Layout.fillHeight: true }
                }
            }

            // Search results, or all apps
            Card {
                visible: home.browsing
                Layout.fillWidth: true
                Layout.fillHeight: true
                title: root.query === "" ? i18n("All apps") : i18np("%1 app", "%1 apps", root.results.length)
                action: i18n("Back to Home")
                onActionTriggered: { search.text = ""; root.showAll = false; }
                PlasmaComponents3.ItemDelegate {
                    visible: !root.novrinServer && root.query.trim() !== ""
                    Layout.fillWidth: true
                    icon.name: "novrin-launcher-symbolic"
                    text: i18n("Ask ECHO: “%1”", root.query.trim())
                    onClicked: root.ask(root.query.trim())
                }
                AppGrid {
                    id: resultGrid
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    model: root.results
                }
            }

            Item { Layout.fillHeight: true; visible: !home.browsing }
            // Hint and session buttons
            RowLayout {
                Layout.fillWidth: true
                Layout.topMargin: Kirigami.Units.smallSpacing
                Text {
                    Layout.fillWidth: true
                    text: i18n("Right-click an app to add or remove it from Favourites.")
                    color: Qt.alpha(Kirigami.Theme.textColor, 0.55)
                    font.pointSize: Kirigami.Theme.smallFont.pointSize
                    elide: Text.ElideRight
                }
                Repeater {
                    model: [
                        { icon: "configure", label: i18n("Settings"), act: () => root.launch("systemsettings.desktop") },
                        { icon: "system-lock-screen", label: i18n("Lock"), act: () => root.power("lock") },
                        { icon: "system-log-out", label: i18n("Log out"), act: () => root.power("logout") },
                        { icon: "system-suspend", label: i18n("Sleep"), act: () => root.power("sleep") },
                        { icon: "system-reboot", label: i18n("Restart"), act: () => root.power("restart") },
                        { icon: "system-shutdown", label: i18n("Shut down"), act: () => root.power("shutdown") }
                    ]
                    delegate: PlasmaComponents3.ToolButton {
                        required property var modelData
                        icon.name: modelData.icon
                        display: QQC2.AbstractButton.IconOnly
                        text: modelData.label
                        Accessible.name: modelData.label
                        PlasmaComponents3.ToolTip.text: modelData.label
                        PlasmaComponents3.ToolTip.visible: hovered
                        PlasmaComponents3.ToolTip.delay: Kirigami.Units.toolTipDelay
                        onClicked: modelData.act()
                    }
                }
            }
        }
    }
}
