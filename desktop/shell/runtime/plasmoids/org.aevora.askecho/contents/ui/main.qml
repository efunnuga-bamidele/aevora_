// Aevora Ask ECHO (Release thirteen): ask ECHO, Aevora's offline assistant, from the desktop.
// Enter hands the question to ECHO exactly as Aevora Home's "Ask ECHO" does: `aevora-home ask
// QUESTION`, which opens the native ECHO app with the question as one argument (never through a
// shell) or says how to install ECHO when it is missing. Three starter questions ask in one click.
// The card is the look's own desktop widget glass; every colour inside comes from Kirigami's theme.
// Original Aevora work.
import QtQuick
import QtQuick.Layouts
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.components as PlasmaComponents3
import org.kde.plasma.plasma5support as P5Support
import org.kde.kirigami as Kirigami

PlasmoidItem {
    id: root

    readonly property var suggestions: [i18n("Plan my day"), i18n("Explain an error message"), i18n("Summarise a document")]

    Plasmoid.icon: "org.aevora.echo"
    toolTipMainText: i18n("Ask ECHO")
    toolTipSubText: i18n("Your offline assistant")
    preferredRepresentation: Plasmoid.formFactor === PlasmaCore.Types.Planar ? fullRepresentation : compactRepresentation
    Plasmoid.backgroundHints: PlasmaCore.Types.StandardBackground | PlasmaCore.Types.ConfigurableBackground

    P5Support.DataSource { id: shell; engine: "executable"; onNewData: source => disconnectSource(source) }
    // Single-quote a value for the shell that runs the command (as Aevora Home does).
    function sq(text) { return "'" + String(text).replace(/'/g, "'\\''") + "'"; }
    function ask(question) {
        const q = String(question).trim();
        if (q === "") return;
        shell.connectSource("aevora-home ask " + sq(q));
    }

    compactRepresentation: Kirigami.Icon {
        source: Plasmoid.icon
        active: compactMouse.containsMouse
        MouseArea { id: compactMouse; anchors.fill: parent; hoverEnabled: true; onClicked: root.expanded = !root.expanded }
    }

    fullRepresentation: Item {
        Layout.preferredWidth: Kirigami.Units.gridUnit * 18
        Layout.preferredHeight: content.implicitHeight + Kirigami.Units.largeSpacing * 2
        Layout.minimumWidth: Kirigami.Units.gridUnit * 12
        Layout.minimumHeight: content.implicitHeight + Kirigami.Units.largeSpacing * 2

        ColumnLayout {
            id: content
            anchors.fill: parent
            anchors.margins: Kirigami.Units.largeSpacing
            spacing: Kirigami.Units.largeSpacing

            RowLayout {
                Layout.fillWidth: true
                Kirigami.Icon { source: Plasmoid.icon; implicitWidth: Kirigami.Units.iconSizes.small; implicitHeight: implicitWidth }
                PlasmaComponents3.Label { text: i18n("Ask ECHO"); font.weight: Font.DemiBold; Layout.fillWidth: true }
            }

            PlasmaComponents3.TextField {
                id: question
                Layout.fillWidth: true
                placeholderText: i18n("Ask anything, then press Enter")
                Accessible.name: i18n("Question for ECHO")
                onAccepted: { root.ask(text); text = ""; }
            }

            Flow {
                Layout.fillWidth: true
                spacing: Kirigami.Units.smallSpacing
                Repeater {
                    model: root.suggestions
                    Rectangle {
                        id: chip
                        required property string modelData
                        width: chipLabel.implicitWidth + Kirigami.Units.gridUnit * 1.2
                        height: Kirigami.Units.gridUnit * 1.7
                        radius: height / 2
                        color: chipArea.containsMouse ? Qt.alpha(Kirigami.Theme.highlightColor, 0.22)
                                                      : Qt.alpha(Kirigami.Theme.highlightColor, 0.12)
                        border.width: chip.activeFocus ? 2 : 1
                        border.color: chip.activeFocus ? Kirigami.Theme.focusColor : Qt.alpha(Kirigami.Theme.highlightColor, 0.35)
                        activeFocusOnTab: true
                        Accessible.role: Accessible.Button
                        Accessible.name: modelData
                        Keys.onPressed: event => {
                            if (event.key === Qt.Key_Space || event.key === Qt.Key_Return) { root.ask(chip.modelData); event.accepted = true; }
                        }
                        PlasmaComponents3.Label {
                            id: chipLabel
                            anchors.centerIn: parent
                            text: chip.modelData
                            font: Kirigami.Theme.smallFont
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
        }
    }
}
