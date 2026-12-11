// Task Manager's "Startup apps" page: the apps and services that start when you sign in, each
// with a switch, as on Windows. All work is done by /usr/bin/aevora-startup (TSV out); this file
// runs it through Plasma5Support's executable engine, as the org.aevora.* plasmoids do.
// KDE's and Aevora's own session pieces (source "system") are listed with the switch disabled.
// Theme colours only. Original Aevora work.
import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.ksysguard.faces as Faces
import org.kde.plasma.plasma5support as P5Support

Faces.SensorFace {
    id: root
    Layout.minimumHeight: Kirigami.Units.gridUnit * 10
    Layout.minimumWidth: Kirigami.Units.gridUnit * 16

    property var items: []
    property bool busy: false
    property string error: ""
    property string message: ""
    // Requests in flight: source name -> function that takes the engine's data.
    property var pending: ({})
    property int runs: 0
    readonly property var shown: {
        const q = search.text.trim().toLowerCase();
        return q === "" ? items : items.filter(i => (i.name + " " + i.command + " " + i.id).toLowerCase().includes(q));
    }

    // Single-quote a value for the shell (the executable engine runs a command line).
    function sq(s) { return "'" + String(s).replace(/'/g, "'\\''") + "'"; }
    function run(args, done) {
        runs += 1;
        const source = "aevora-startup " + args.map(sq).join(" ") + " #" + runs;  // unique per request
        pending[source] = done;
        shell.connectSource(source);
    }
    P5Support.DataSource {
        id: shell
        engine: "executable"
        onNewData: (source, data) => {
            const done = root.pending[source];
            delete root.pending[source];
            disconnectSource(source);
            if (done) done(data);
        }
    }

    function refresh() {
        busy = true;
        run(["list"], data => {
            root.busy = false;
            root.error = data["exit code"] === 0 ? "" : ((data["stderr"] || "").trim() || i18n("Startup apps could not be read"));
            root.items = (data["stdout"] || "").split("\n").filter(l => l !== "").map(l => {
                const f = l.split("\t");
                return { id: f[0], kind: f[1], name: f[2], enabled: f[3] === "yes", icon: f[4],
                         command: f[5] || "", system: f[6] === "system" };
            });
        });
    }
    function toggle(item, on) {
        busy = true;
        run([on ? "enable" : "disable", item.id], data => {
            root.message = data["exit code"] === 0 ? (data["stdout"] || "").trim() : (data["stderr"] || "").trim();
            refresh();
        });
    }
    Component.onCompleted: refresh()

    contentItem: ColumnLayout {
        spacing: 0

        RowLayout {
            Layout.fillWidth: true
            Layout.margins: Kirigami.Units.largeSpacing
            spacing: Kirigami.Units.largeSpacing
            Kirigami.Heading {
                Layout.fillWidth: true
                level: 2
                text: i18n("Apps that start when you sign in")
                elide: Text.ElideRight
            }
            QQC2.BusyIndicator {
                Layout.preferredWidth: Kirigami.Units.iconSizes.smallMedium
                Layout.preferredHeight: Kirigami.Units.iconSizes.smallMedium
                running: root.busy
                visible: root.busy
            }
            Kirigami.SearchField {
                id: search
                Layout.preferredWidth: Kirigami.Units.gridUnit * 14
            }
            QQC2.ToolButton {
                icon.name: "view-refresh"
                text: i18n("Refresh")
                display: QQC2.AbstractButton.IconOnly
                QQC2.ToolTip.text: text
                QQC2.ToolTip.visible: hovered
                onClicked: root.refresh()
            }
        }
        Kirigami.InlineMessage {
            Layout.fillWidth: true
            Layout.leftMargin: Kirigami.Units.largeSpacing
            Layout.rightMargin: Kirigami.Units.largeSpacing
            visible: text !== ""
            type: root.error !== "" ? Kirigami.MessageType.Error : Kirigami.MessageType.Information
            text: root.error || root.message
            showCloseButton: root.error === ""
            onVisibleChanged: if (!visible) root.message = ""
        }
        Kirigami.Separator { Layout.fillWidth: true }

        QQC2.ScrollView {
            Layout.fillWidth: true
            Layout.fillHeight: true
            ListView {
                id: list
                clip: true
                model: root.shown
                Kirigami.PlaceholderMessage {
                    anchors.centerIn: parent
                    width: parent.width - Kirigami.Units.gridUnit * 4
                    visible: list.count === 0 && !root.busy
                    icon.name: "system-run"
                    text: search.text !== "" ? i18n("Nothing matches “%1”", search.text) : i18n("Nothing starts when you sign in")
                }
                delegate: QQC2.ItemDelegate {
                    id: row
                    required property var modelData
                    width: ListView.view.width
                    hoverEnabled: true
                    down: false
                    onClicked: if (!modelData.system) toggleSwitch.toggle()
                    contentItem: RowLayout {
                        spacing: Kirigami.Units.largeSpacing
                        Kirigami.Icon {
                            Layout.preferredWidth: Kirigami.Units.iconSizes.medium
                            Layout.preferredHeight: Kirigami.Units.iconSizes.medium
                            source: row.modelData.icon
                            fallback: row.modelData.kind === "service" ? "system-run" : "application-x-executable"
                        }
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 0
                            RowLayout {
                                spacing: Kirigami.Units.smallSpacing
                                QQC2.Label {
                                    Layout.maximumWidth: row.width * 0.5
                                    text: row.modelData.name
                                    font.bold: true
                                    elide: Text.ElideRight
                                }
                                Rectangle {  // the Service / App tag
                                    implicitWidth: tag.implicitWidth + Kirigami.Units.smallSpacing * 2
                                    implicitHeight: tag.implicitHeight + 2
                                    radius: Kirigami.Units.cornerRadius
                                    color: Kirigami.ColorUtils.linearInterpolation(Kirigami.Theme.backgroundColor,
                                        row.modelData.kind === "service" ? Kirigami.Theme.neutralTextColor : Kirigami.Theme.highlightColor, 0.2)
                                    QQC2.Label {
                                        id: tag
                                        anchors.centerIn: parent
                                        text: row.modelData.kind === "service" ? i18n("Service") : i18n("App")
                                        font: Kirigami.Theme.smallFont
                                    }
                                }
                                Item { Layout.fillWidth: true }
                            }
                            QQC2.Label {
                                Layout.fillWidth: true
                                text: row.modelData.command
                                color: Kirigami.Theme.disabledTextColor
                                font: Kirigami.Theme.smallFont
                                elide: Text.ElideRight
                                visible: text !== ""
                            }
                        }
                        QQC2.Label {
                            visible: row.modelData.system
                            text: i18n("Part of Aevora")
                            color: Kirigami.Theme.disabledTextColor
                            font: Kirigami.Theme.smallFont
                        }
                        QQC2.Switch {
                            id: toggleSwitch
                            enabled: !row.modelData.system && !root.busy
                            checked: row.modelData.enabled
                            onToggled: root.toggle(row.modelData, checked)
                            QQC2.ToolTip.text: row.modelData.system ? i18n("Part of Aevora")
                                : checked ? i18n("Starts when you sign in") : i18n("Does not start when you sign in")
                            QQC2.ToolTip.visible: hovered
                        }
                    }
                }
            }
        }

        Kirigami.Separator { Layout.fillWidth: true }
        QQC2.Label {
            Layout.fillWidth: true
            Layout.margins: Kirigami.Units.largeSpacing
            text: i18n("Changes take effect the next time you sign in.")
            color: Kirigami.Theme.disabledTextColor
            wrapMode: Text.Wrap
        }
    }
}
