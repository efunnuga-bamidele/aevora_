// The Aevora Storage popup: Drives, Health, Largest and Clean up. Theme colours only.
// A cleanup runs only from the confirmation dialog at the end of this file, after the person
// has read exactly what it removes. Original Aevora work.
import QtQuick
import QtQuick.Layouts
import org.kde.plasma.plasmoid
import org.kde.plasma.components as PC3
import org.kde.plasma.extras as PlasmaExtras
import org.kde.kirigami as Kirigami

PlasmaExtras.Representation {
    id: view
    property var store

    readonly property int pad: Kirigami.Units.largeSpacing * 2
    readonly property color trackColor: Kirigami.ColorUtils.linearInterpolation(
        Kirigami.Theme.backgroundColor, Kirigami.Theme.textColor, 0.15)
    readonly property color dimText: Kirigami.Theme.disabledTextColor

    // In its own window (plasmawindowed) there is no "popup opened": scan when shown.
    Component.onCompleted: if (store.windowed) store.refreshAll()

    function roleName(role) {
        return { system: i18n("System drive"), home: i18n("Home"), boot: i18n("Boot"),
                 removable: i18n("Removable drive") }[role] || i18n("Drive");
    }
    function roleIcon(role) {
        return { home: "user-home", removable: "drive-removable-media" }[role] || "drive-harddisk";
    }
    function statusName(status) {
        return { good: i18n("Good"), warning: i18n("Needs attention"), failing: i18n("Failing") }[status]
            || i18n("Unavailable");
    }
    function statusColor(status) {
        return { good: Kirigami.Theme.positiveTextColor, warning: Kirigami.Theme.neutralTextColor,
                 failing: Kirigami.Theme.negativeTextColor }[status] || view.dimText;
    }
    function healthDetails(disk) {
        const parts = [];
        if (disk.temperature_c !== undefined && disk.temperature_c !== null)
            parts.push(i18n("%1 °C", Math.round(disk.temperature_c)));
        if (disk.percent_used !== undefined) parts.push(i18n("%1% worn", disk.percent_used));
        if (disk.bad_sectors > 0) parts.push(i18np("%1 bad sector", "%1 bad sectors", disk.bad_sectors));
        if (disk.power_on_hours !== undefined && disk.power_on_hours !== null)
            parts.push(i18np("%1 hour powered on", "%1 hours powered on", disk.power_on_hours));
        return parts.join("  ·  ");
    }

    header: PlasmaExtras.PlasmoidHeading {
        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: view.pad - Kirigami.Units.smallSpacing
            spacing: Kirigami.Units.smallSpacing
            PlasmaExtras.Heading {
                Layout.fillWidth: true
                level: 1
                text: i18n("Storage")
            }
            PC3.BusyIndicator {
                Layout.preferredWidth: Kirigami.Units.iconSizes.smallMedium
                Layout.preferredHeight: Kirigami.Units.iconSizes.smallMedium
                running: visible
                visible: view.store.drivesBusy || view.store.healthBusy || view.store.largestBusy
                    || view.store.cleanableBusy || view.store.cleaningId !== ""
            }
            PC3.ToolButton {
                icon.name: "view-refresh"
                text: i18n("Refresh")
                display: PC3.AbstractButton.IconOnly
                PC3.ToolTip.text: text
                PC3.ToolTip.visible: hovered
                onClicked: view.store.refreshAll()
            }
        }
    }

    contentItem: PC3.ScrollView {
        id: scroll
        PC3.ScrollBar.horizontal.policy: PC3.ScrollBar.AlwaysOff

        ColumnLayout {
            width: scroll.availableWidth
            spacing: Kirigami.Units.largeSpacing

            // --- Drives -------------------------------------------------------------------
            PlasmaExtras.Heading {
                Layout.topMargin: view.pad / 2
                Layout.leftMargin: view.pad
                level: 3
                text: i18n("Drives")
            }
            PC3.Label {
                Layout.leftMargin: view.pad
                Layout.rightMargin: view.pad
                Layout.fillWidth: true
                visible: view.store.drivesError !== ""
                text: view.store.drivesError
                color: Kirigami.Theme.negativeTextColor
                wrapMode: Text.Wrap
            }
            Repeater {
                model: view.store.drives
                delegate: ColumnLayout {
                    required property var modelData
                    Layout.fillWidth: true
                    Layout.leftMargin: view.pad
                    Layout.rightMargin: view.pad
                    spacing: Kirigami.Units.smallSpacing
                    RowLayout {
                        spacing: Kirigami.Units.largeSpacing
                        Kirigami.Icon {
                            Layout.preferredWidth: Kirigami.Units.iconSizes.medium
                            Layout.preferredHeight: Kirigami.Units.iconSizes.medium
                            source: view.roleIcon(modelData.role)
                        }
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 0
                            PC3.Label {
                                Layout.fillWidth: true
                                text: modelData.label
                                font.bold: true
                                elide: Text.ElideRight
                            }
                            PC3.Label {
                                Layout.fillWidth: true
                                text: view.roleName(modelData.role) + "  ·  " + modelData.mount_point
                                color: view.dimText
                                font: Kirigami.Theme.smallFont
                                elide: Text.ElideMiddle
                            }
                        }
                        PC3.Label {
                            text: i18n("%1 of %2", view.store.formatBytes(modelData.used_bytes),
                                       view.store.formatBytes(modelData.total_bytes))
                        }
                    }
                    Rectangle {  // the fill bar
                        Layout.fillWidth: true
                        Layout.preferredHeight: Math.round(Kirigami.Units.gridUnit * 0.7)
                        radius: height / 2
                        color: view.trackColor
                        Rectangle {
                            height: parent.height
                            width: Math.max(height, parent.width * Math.min(1, modelData.percent / 100))
                            radius: height / 2
                            color: view.store.fillColor(modelData.percent)
                        }
                    }
                    PC3.Label {
                        text: i18n("%1 free  ·  %2% used", view.store.formatBytes(modelData.free_bytes),
                                   Math.round(modelData.percent))
                        color: view.dimText
                        font: Kirigami.Theme.smallFont
                    }
                }
            }

            // --- Health -------------------------------------------------------------------
            PlasmaExtras.Heading {
                Layout.topMargin: Kirigami.Units.largeSpacing
                Layout.leftMargin: view.pad
                level: 3
                text: i18n("Health")
            }
            PC3.Label {
                Layout.leftMargin: view.pad
                Layout.rightMargin: view.pad
                Layout.fillWidth: true
                visible: text !== ""
                wrapMode: Text.Wrap
                color: view.dimText
                text: !view.store.health ? (view.store.healthBusy ? i18n("Reading disk health…") : "")
                    : view.store.health.error ? view.store.health.error
                    : !view.store.health.available
                        ? i18n("Disk health is unavailable: %1", view.store.health.reason || "")
                    : view.store.health.drives.length === 0 ? i18n("No disks reported.") : ""
            }
            Repeater {
                model: view.store.health && view.store.health.available ? view.store.health.drives : []
                delegate: RowLayout {
                    required property var modelData
                    Layout.fillWidth: true
                    Layout.leftMargin: view.pad
                    Layout.rightMargin: view.pad
                    spacing: Kirigami.Units.largeSpacing
                    Kirigami.Icon {
                        Layout.preferredWidth: Kirigami.Units.iconSizes.medium
                        Layout.preferredHeight: Kirigami.Units.iconSizes.medium
                        Layout.alignment: Qt.AlignTop
                        source: modelData.removable ? "drive-removable-media" : "drive-harddisk"
                    }
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 0
                        RowLayout {
                            PC3.Label {
                                Layout.fillWidth: true
                                text: modelData.model || modelData.id
                                font.bold: true
                                elide: Text.ElideRight
                            }
                            PC3.Label {
                                text: view.statusName(modelData.status)
                                color: view.statusColor(modelData.status)
                                font.bold: true
                            }
                        }
                        PC3.Label {
                            Layout.fillWidth: true
                            wrapMode: Text.Wrap
                            color: view.dimText
                            font: Kirigami.Theme.smallFont
                            text: modelData.status === "unavailable"
                                ? i18n("This disk does not report its health.")
                                : view.healthDetails(modelData)
                        }
                    }
                }
            }

            // --- Largest ------------------------------------------------------------------
            PlasmaExtras.Heading {
                Layout.topMargin: Kirigami.Units.largeSpacing
                Layout.leftMargin: view.pad
                level: 3
                text: i18n("Largest in your home folder")
            }
            PC3.Label {
                Layout.leftMargin: view.pad
                Layout.rightMargin: view.pad
                Layout.fillWidth: true
                visible: text !== ""
                wrapMode: Text.Wrap
                color: view.dimText
                text: view.store.largestBusy ? i18n("Looking for what uses the most space…")
                    : !view.store.largest ? ""
                    : view.store.largest.error ? view.store.largest.error
                    : view.store.largest.partial ? i18n("The scan stopped early, so some sizes may be too small.") : ""
            }
            Repeater {
                model: [
                    { title: i18n("Folders"), key: "folders", icon: "folder" },
                    { title: i18n("Files"), key: "files", icon: "text-x-generic" }
                ]
                delegate: ColumnLayout {
                    id: group
                    required property var modelData
                    readonly property var entries: view.store.largest && !view.store.largest.error
                        ? (view.store.largest[modelData.key] || []).slice(0, 8) : []
                    Layout.fillWidth: true
                    visible: entries.length > 0
                    spacing: 0
                    PC3.Label {
                        Layout.leftMargin: view.pad
                        text: group.modelData.title
                        color: view.dimText
                        font: Kirigami.Theme.smallFont
                    }
                    Repeater {
                        model: group.entries
                        delegate: PC3.ItemDelegate {
                            required property var modelData
                            Layout.fillWidth: true
                            leftPadding: view.pad
                            rightPadding: view.pad
                            PC3.ToolTip.text: i18n("Open %1 in Dolphin", group.modelData.key === "folders"
                                ? modelData.path : view.store.parentOf(modelData.path))
                            PC3.ToolTip.visible: hovered
                            PC3.ToolTip.delay: Kirigami.Units.toolTipDelay
                            onClicked: view.store.openFolder(group.modelData.key === "folders"
                                ? modelData.path : view.store.parentOf(modelData.path))
                            contentItem: RowLayout {
                                spacing: Kirigami.Units.largeSpacing
                                Kirigami.Icon {
                                    Layout.preferredWidth: Kirigami.Units.iconSizes.small
                                    Layout.preferredHeight: Kirigami.Units.iconSizes.small
                                    source: group.modelData.icon
                                }
                                PC3.Label {
                                    Layout.fillWidth: true
                                    text: modelData.name
                                    elide: Text.ElideMiddle
                                }
                                PC3.Label {
                                    text: view.store.formatBytes(modelData.bytes)
                                    color: view.dimText
                                }
                            }
                        }
                    }
                }
            }

            // --- Clean up -----------------------------------------------------------------
            PlasmaExtras.Heading {
                Layout.topMargin: Kirigami.Units.largeSpacing
                Layout.leftMargin: view.pad
                level: 3
                text: i18n("Clean up")
            }
            Kirigami.InlineMessage {
                Layout.fillWidth: true
                Layout.leftMargin: view.pad
                Layout.rightMargin: view.pad
                visible: view.store.cleanMessage !== ""
                type: view.store.cleanOk ? Kirigami.MessageType.Positive : Kirigami.MessageType.Error
                text: view.store.cleanMessage
                showCloseButton: true
                onVisibleChanged: if (!visible) view.store.cleanMessage = ""
            }
            PC3.Label {
                Layout.leftMargin: view.pad
                Layout.rightMargin: view.pad
                Layout.fillWidth: true
                visible: text !== ""
                wrapMode: Text.Wrap
                color: view.dimText
                text: !view.store.cleanable ? (view.store.cleanableBusy ? i18n("Measuring what can be cleaned…") : "")
                    : view.store.cleanable.error ? view.store.cleanable.error
                    : (view.store.cleanable.items || []).length === 0 ? i18n("Nothing to clean up.") : ""
            }
            Repeater {
                model: view.store.cleanable && !view.store.cleanable.error ? (view.store.cleanable.items || []) : []
                delegate: RowLayout {
                    required property var modelData
                    Layout.fillWidth: true
                    Layout.leftMargin: view.pad
                    Layout.rightMargin: view.pad
                    spacing: Kirigami.Units.largeSpacing
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 0
                        PC3.Label {
                            Layout.fillWidth: true
                            text: modelData.label
                            elide: Text.ElideRight
                        }
                        PC3.Label {
                            Layout.fillWidth: true
                            wrapMode: Text.Wrap
                            color: view.dimText
                            font: Kirigami.Theme.smallFont
                            text: modelData.note ? modelData.note
                                : modelData.available ? view.store.formatBytes(modelData.bytes)
                                : i18n("Already empty")
                        }
                    }
                    PC3.Button {
                        text: view.store.cleaningId === modelData.id ? i18n("Cleaning…") : i18n("Clean…")
                        enabled: modelData.available === true && view.store.cleaningId === ""
                        onClicked: {
                            confirmClean.item = modelData;
                            confirmClean.open();
                        }
                    }
                }
            }
            Item { Layout.preferredHeight: view.pad / 2 }
        }
    }

    // The only place a cleanup starts: after the person reads what it removes and picks "Clean".
    Kirigami.PromptDialog {
        id: confirmClean
        property var item: null
        title: item ? i18n("Clean %1?", item.label) : ""
        subtitle: item ? view.store.describeCleanup(item) : ""
        standardButtons: Kirigami.Dialog.NoButton
        customFooterActions: [
            Kirigami.Action {
                text: i18n("Cancel")
                icon.name: "dialog-cancel"
                onTriggered: confirmClean.reject()
            },
            Kirigami.Action {
                text: i18n("Clean")
                icon.name: "edit-clear-all"
                enabled: view.store.cleaningId === ""
                onTriggered: confirmClean.accept()
            }
        ]
        onAccepted: {
            if (view.store.cleaningId !== "") return;  // one cleanup at a time
            const item = confirmClean.item;
            // Flatpak: exactly the runtimes the dialog named, each re-checked as unused.
            const refs = item.id === "flatpak-unused" ? (item.refs || []).flatMap(r => ["--ref", r]) : [];
            view.store.cleanMessage = "";
            view.store.cleaningId = item.id;
            view.store.run(["clean", item.id, "--confirm"].concat(refs), view.store.cleaned);
        }
    }
}
