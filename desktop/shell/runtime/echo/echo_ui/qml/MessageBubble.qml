import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami

// One chat message. The person's own messages sit on the right in the accent colour;
// ECHO's answers sit on the left and are shown as Markdown while they stream in.
// Both sides keep to a centred column of readable width, however wide the window is.
Item {
    id: bubble
    required property string role
    required property string text
    required property bool pending
    required property int index
    required property var attachments  // E13: file names sent with this message
    property bool last: false
    signal editRequested(int row, string text)  // the person's own message, to change and send again
    readonly property bool mine: role === "user"
    property real columnWidth: Kirigami.Units.gridUnit * 48  // the chat's readable column
    readonly property real column: Math.min(width, columnWidth)
    readonly property real inset: (width - column) / 2
    readonly property real margin: Kirigami.Units.largeSpacing * 2
    readonly property real maxWidth: mine ? column * 0.75 : column - margin * 2
    function edgeX(itemWidth) {  // the person's on the column's right edge, ECHO's on its left
        return mine ? inset + column - itemWidth - margin : inset + margin
    }

    implicitHeight: frame.y + frame.height + (tools.visible ? tools.height : 0)
                    + (myTools.visible ? myTools.height : 0) + Kirigami.Units.largeSpacing

    // E13: the attachments' chips above the message
    Flow {
        id: chips
        x: bubble.edgeX(width)
        width: Math.min(bubble.maxWidth, implicitWidth)
        spacing: Kirigami.Units.smallSpacing
        Repeater {
            model: bubble.attachments
            Kirigami.Chip {
                required property string modelData
                text: modelData
                icon.name: "mail-attachment"
                checkable: false
                closable: false
            }
        }
    }

    Rectangle {
        id: frame
        y: bubble.attachments.length > 0 ? chips.height + Kirigami.Units.smallSpacing : 0
        visible: bubble.text !== "" || bubble.pending || bubble.attachments.length === 0
        x: bubble.edgeX(width)
        width: Math.min(bubble.maxWidth, body.implicitWidth + Kirigami.Units.largeSpacing * 3)
        height: body.implicitHeight + Kirigami.Units.largeSpacing * 2 + (scroller.wide ? sideways.height : 0)
        radius: Kirigami.Units.largeSpacing * 1.5
        color: bubble.mine ? Kirigami.Theme.highlightColor : Kirigami.Theme.alternateBackgroundColor
        border.width: bubble.mine ? 0 : 1
        border.color: Qt.alpha(Kirigami.Theme.textColor, 0.08)

        // A table or code line wider than the bubble scrolls sideways inside it.
        Flickable {
            id: scroller
            readonly property bool wide: body.contentWidth > width + 1
            anchors.fill: parent
            anchors.margins: Kirigami.Units.largeSpacing
            anchors.leftMargin: Kirigami.Units.largeSpacing * 1.5
            anchors.rightMargin: Kirigami.Units.largeSpacing * 1.5
            clip: wide
            interactive: wide
            flickableDirection: Flickable.HorizontalFlick
            boundsBehavior: Flickable.StopAtBounds
            contentWidth: Math.max(width, body.contentWidth)
            contentHeight: body.implicitHeight
            QQC2.ScrollBar.horizontal: QQC2.ScrollBar {
                id: sideways
                policy: scroller.wide ? QQC2.ScrollBar.AlwaysOn : QQC2.ScrollBar.AlwaysOff
            }
            TextEdit {
                id: body
                width: scroller.width
                readOnly: true
                selectByMouse: true
                wrapMode: TextEdit.Wrap
                textFormat: bubble.mine ? TextEdit.PlainText : TextEdit.MarkdownText
                color: bubble.mine ? Kirigami.Theme.highlightedTextColor : Kirigami.Theme.textColor
                selectionColor: Kirigami.Theme.highlightColor
                font: Kirigami.Theme.defaultFont
                text: bubble.text === "" && bubble.pending ? "…" : bubble.text
            }
        }
    }

    // E13: copy an answer; answer the last question again
    RowLayout {
        id: tools
        anchors.top: frame.bottom
        x: bubble.inset + bubble.margin
        visible: !bubble.mine && !bubble.pending && bubble.text !== ""
        spacing: 0
        QQC2.ToolButton {
            icon.name: "edit-copy"
            display: QQC2.AbstractButton.IconOnly
            text: qsTr("Copy")
            QQC2.ToolTip.text: text
            QQC2.ToolTip.visible: hovered
            onClicked: echo.copyText(bubble.text)
        }
        QQC2.ToolButton {  // voice (E16)
            icon.name: "audio-volume-high"
            display: QQC2.AbstractButton.IconOnly
            text: qsTr("Read aloud")
            QQC2.ToolTip.text: text
            QQC2.ToolTip.visible: hovered
            onClicked: echo.readAloud(bubble.text)
        }
        QQC2.ToolButton {
            visible: bubble.last
            enabled: !echo.busy
            icon.name: "view-refresh"
            display: QQC2.AbstractButton.IconOnly
            text: qsTr("Answer again")
            QQC2.ToolTip.text: text
            QQC2.ToolTip.visible: hovered
            onClicked: echo.regenerate()
        }
    }

    // The person's own message: copy it, or change it and send it again (ChatPage's composer)
    RowLayout {
        id: myTools
        anchors.top: frame.bottom
        x: bubble.inset + bubble.column - width - bubble.margin
        visible: bubble.mine && bubble.text !== ""
        spacing: 0
        QQC2.ToolButton {
            icon.name: "edit-copy"
            display: QQC2.AbstractButton.IconOnly
            text: qsTr("Copy")
            QQC2.ToolTip.text: text
            QQC2.ToolTip.visible: hovered
            onClicked: echo.copyText(bubble.text)
        }
        QQC2.ToolButton {
            enabled: !echo.busy
            icon.name: "document-edit"
            display: QQC2.AbstractButton.IconOnly
            text: qsTr("Edit")
            QQC2.ToolTip.text: text
            QQC2.ToolTip.visible: hovered
            onClicked: bubble.editRequested(bubble.index, bubble.text)
        }
    }
}
