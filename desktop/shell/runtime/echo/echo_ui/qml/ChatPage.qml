import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import Qt.labs.qmlmodels  // E11 Guardian: DelegateChooser for review cards
import org.kde.kirigami as Kirigami

Kirigami.Page {
    id: page
    signal openLibrary()
    signal openGuardian()  // E11 Guardian
    title: "ECHO"
    padding: 0

    actions: [
        Kirigami.Action {
            text: qsTr("New chat")
            icon.name: "list-add"
            enabled: !echo.busy
            onTriggered: echo.newChat()
        },
        Kirigami.Action {
            text: qsTr("Models")
            icon.name: "view-list-details"
            onTriggered: page.openLibrary()
        },
        // --- E11 Guardian: the page, and Stop as the kill switch ---
        Kirigami.Action {
            text: qsTr("Guardian")
            icon.name: "security-medium"
            onTriggered: page.openGuardian()
        },
        Kirigami.Action {
            text: qsTr("Stop ECHO")
            icon.name: "process-stop"
            displayHint: Kirigami.DisplayHint.AlwaysHide
            onTriggered: echo.stop()
        }
        // --- end E11 ---
    ]

    RowLayout {
        anchors.fill: parent
        spacing: 0

        // Chat list
        ListView {
            id: chats
            Layout.preferredWidth: Kirigami.Units.gridUnit * 14
            Layout.fillHeight: true
            clip: true
            model: echo.conversations
            header: Kirigami.Heading {
                level: 5
                text: qsTr("Chats")
                opacity: 0.7
                leftPadding: Kirigami.Units.largeSpacing * 2
                topPadding: Kirigami.Units.largeSpacing * 2
                bottomPadding: Kirigami.Units.smallSpacing
            }
            delegate: QQC2.ItemDelegate {
                required property var modelData
                width: ListView.view.width
                text: modelData.title
                highlighted: modelData.id === echo.currentConversation
                onClicked: echo.openChat(modelData.id)
            }
            QQC2.Label {
                anchors.centerIn: parent
                visible: chats.count === 0
                text: qsTr("No chats yet")
                opacity: 0.6
            }
        }

        Kirigami.Separator { Layout.fillHeight: true }

        // Conversation
        ColumnLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 0

            ListView {
                id: conversation
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                spacing: Kirigami.Units.largeSpacing
                topMargin: Kirigami.Units.largeSpacing * 2
                bottomMargin: Kirigami.Units.largeSpacing * 2
                model: echo.messages
                onCountChanged: positionViewAtEnd()
                delegate: DelegateChooser {  // E11 Guardian: "review" rows are cards
                    role: "role"
                    DelegateChoice {
                        roleValue: "review"
                        ReviewCard { width: ListView.view.width }
                    }
                    DelegateChoice {
                        MessageBubble {
                            width: ListView.view.width
                            onTextChanged: if (pending) conversation.positionViewAtEnd()
                        }
                    }
                }

                ColumnLayout {
                    anchors.centerIn: parent
                    width: Math.min(parent.width - Kirigami.Units.gridUnit * 4, Kirigami.Units.gridUnit * 24)
                    visible: conversation.count === 0
                    spacing: Kirigami.Units.largeSpacing
                    Kirigami.Icon {
                        Layout.alignment: Qt.AlignHCenter
                        source: "org.aevora.echo"  // Dele's companion avatar
                        fallback: "aevora"
                        implicitWidth: Kirigami.Units.iconSizes.enormous
                        implicitHeight: Kirigami.Units.iconSizes.enormous
                    }
                    Kirigami.Heading {
                        Layout.fillWidth: true
                        horizontalAlignment: Text.AlignHCenter
                        text: qsTr("What can I help with?")
                    }
                    QQC2.Label {
                        Layout.fillWidth: true
                        horizontalAlignment: Text.AlignHCenter
                        wrapMode: Text.Wrap
                        opacity: 0.7
                        text: qsTr("ECHO answers on this computer. Nothing you type leaves it.")
                    }
                }
            }

            QQC2.Label {
                Layout.fillWidth: true
                Layout.leftMargin: Kirigami.Units.largeSpacing * 2
                visible: echo.status !== ""
                text: echo.status
                wrapMode: Text.Wrap
                opacity: 0.75
            }

            // Composer
            RowLayout {
                Layout.fillWidth: true
                Layout.margins: Kirigami.Units.largeSpacing * 2
                spacing: Kirigami.Units.largeSpacing

                QQC2.ScrollView {
                    Layout.fillWidth: true
                    Layout.maximumHeight: Kirigami.Units.gridUnit * 8
                    QQC2.TextArea {
                        id: composer
                        placeholderText: qsTr("Ask ECHO…")
                        wrapMode: TextEdit.Wrap
                        Keys.onReturnPressed: event => {
                            if (event.modifiers & Qt.ShiftModifier) { event.accepted = false; return }
                            page.submit()
                        }
                        Keys.onEscapePressed: echo.stop()
                    }
                }
                QQC2.Button {
                    icon.name: echo.busy ? "media-playback-stop" : "document-send"
                    text: echo.busy ? qsTr("Stop") : qsTr("Send")
                    enabled: echo.busy || composer.text.trim() !== ""
                    onClicked: echo.busy ? echo.stop() : page.submit()
                }
            }
        }
    }

    // A question from Home, the browser or a second start: in the composer, ready to send.
    Connections {
        target: echo
        function onAskRequested(question) {
            if (question === "") return
            composer.text = question
            composer.cursorPosition = composer.length
            composer.forceActiveFocus()
        }
    }

    function submit() {
        if (echo.busy || composer.text.trim() === "") return
        echo.send(composer.text)
        composer.clear()
    }
}
