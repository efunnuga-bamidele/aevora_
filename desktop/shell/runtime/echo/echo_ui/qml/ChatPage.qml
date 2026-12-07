import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Dialogs
import QtQuick.Layouts
import Qt.labs.qmlmodels  // E11 Guardian: DelegateChooser for review cards
import org.kde.kirigami as Kirigami

Kirigami.Page {
    id: page
    signal openLibrary()
    signal openMemory()  // memory (E12)
    signal openSettings()  // E14
    signal openGuardian()  // E11 Guardian
    signal openDigest()  // digest (E22)
    title: "ECHO"
    padding: 0
    // The conversation and the composer keep to one centred column this wide, so a maximised
    // window reads like a page rather than two edges with a gap between them.
    readonly property real readableWidth: Kirigami.Units.gridUnit * 48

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
        Kirigami.Action {  // E17: only where QtMultimedia and a webcam are present
            text: qsTr("Take a photo")
            icon.name: "camera-photo"
            visible: echo.cameraAvailable
            enabled: !echo.busy
            onTriggered: cameraLoader.active = true
        },
        Kirigami.Action {  // E21: KDE asks to allow the screenshot every time
            text: echo.screenHelp === "looking" ? qsTr("Waiting for the screenshot…") : qsTr("Look at my screen")
            icon.name: "view-preview"
            visible: echo.screenHelp !== "off"
            enabled: echo.screenHelp === "ready" && !echo.busy
            onTriggered: echo.askAboutScreen("")
        },
        Kirigami.Action {  // memory (E12)
            text: qsTr("Memory")
            icon.name: "brain"
            onTriggered: page.openMemory()
        },
        Kirigami.Action {  // E14
            text: qsTr("Settings")
            icon.name: "configure"
            onTriggered: page.openSettings()
        },
        Kirigami.Action {  // digest (E22): only once the Settings switch is on
            text: qsTr("Digest")
            icon.name: "notifications"
            visible: echo.digest.enabled
            onTriggered: page.openDigest()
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
        },
        // --- end E11 ---
        Kirigami.Action {  // voice (E16)
            text: qsTr("Read answers aloud")
            icon.name: "audio-volume-high"
            checkable: true
            checked: echo.readAnswersAloud
            displayHint: Kirigami.DisplayHint.AlwaysHide
            onTriggered: echo.setReadAnswersAloud(checked)
        }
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
            QQC2.ScrollBar.vertical: QQC2.ScrollBar { policy: QQC2.ScrollBar.AsNeeded }
            model: echo.conversations
            // --- projects (E13): which chats are shown; new chats start in that project ---
            header: RowLayout {
                width: ListView.view.width
                spacing: Kirigami.Units.smallSpacing
                QQC2.ComboBox {
                    id: projectBox
                    Layout.fillWidth: true
                    Layout.margins: Kirigami.Units.largeSpacing
                    Layout.rightMargin: 0
                    textRole: "name"
                    model: [{ id: -1, name: qsTr("All chats") }].concat(echo.projects)
                    currentIndex: Math.max(0, model.findIndex(p => p.id === echo.currentProject))
                    onActivated: index => echo.showProject(model[index].id)
                }
                QQC2.ToolButton {
                    Layout.rightMargin: Kirigami.Units.largeSpacing
                    icon.name: "overflow-menu"
                    QQC2.ToolTip.text: qsTr("Projects")
                    QQC2.ToolTip.visible: hovered
                    onClicked: projectMenu.popup()
                    QQC2.Menu {
                        id: projectMenu
                        QQC2.MenuItem {
                            text: qsTr("New project…")
                            icon.name: "folder-new"
                            onTriggered: nameDialog.ask("newProject", -1, "")
                        }
                        QQC2.MenuItem {
                            enabled: echo.currentProject >= 0
                            text: qsTr("Project instructions…")
                            icon.name: "document-edit"
                            onTriggered: instructionsDialog.open()
                        }
                        QQC2.MenuItem {
                            enabled: echo.currentProject >= 0
                            text: qsTr("Rename project…")
                            icon.name: "edit-rename"
                            onTriggered: nameDialog.ask("renameProject", echo.currentProject, page.currentProjectName())
                        }
                        QQC2.MenuItem {
                            enabled: echo.currentProject >= 0
                            text: qsTr("Delete project")
                            icon.name: "edit-delete"
                            onTriggered: deleteProjectDialog.open()
                        }
                    }
                }
            }
            delegate: QQC2.ItemDelegate {
                id: chatRow
                required property var modelData
                width: ListView.view.width
                text: modelData.title
                icon.name: modelData.pinned ? "pin" : ""
                highlighted: modelData.id === echo.currentConversation
                onClicked: echo.openChat(modelData.id)
                TapHandler {
                    acceptedButtons: Qt.RightButton
                    onTapped: chatMenu.popup()
                }
                QQC2.Menu {
                    id: chatMenu
                    QQC2.MenuItem {
                        text: qsTr("Rename…")
                        icon.name: "edit-rename"
                        onTriggered: nameDialog.ask("renameChat", chatRow.modelData.id, chatRow.modelData.title)
                    }
                    QQC2.MenuItem {
                        text: chatRow.modelData.pinned ? qsTr("Unpin") : qsTr("Pin")
                        icon.name: "pin"
                        onTriggered: echo.pinChat(chatRow.modelData.id, !chatRow.modelData.pinned)
                    }
                    QQC2.Menu {
                        title: qsTr("Move to project")
                        QQC2.MenuItem {
                            text: qsTr("No project")
                            enabled: chatRow.modelData.projectId !== -1
                            onTriggered: echo.moveChat(chatRow.modelData.id, -1)
                        }
                        Repeater {
                            model: echo.projects
                            QQC2.MenuItem {
                                required property var modelData
                                text: modelData.name
                                enabled: chatRow.modelData.projectId !== modelData.id
                                onTriggered: echo.moveChat(chatRow.modelData.id, modelData.id)
                            }
                        }
                    }
                    QQC2.MenuItem {
                        text: qsTr("Delete")
                        icon.name: "edit-delete"
                        enabled: !(echo.busy && chatRow.highlighted)
                        onTriggered: echo.deleteChat(chatRow.modelData.id)
                    }
                }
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
                // at the view's right edge, beside the centred column, shown when the chat is longer
                QQC2.ScrollBar.vertical: QQC2.ScrollBar { policy: QQC2.ScrollBar.AsNeeded }
                spacing: Kirigami.Units.largeSpacing
                topMargin: Kirigami.Units.largeSpacing * 2
                bottomMargin: Kirigami.Units.largeSpacing * 2
                model: echo.messages
                onCountChanged: positionViewAtEnd()
                delegate: DelegateChooser {  // E11 Guardian: "review" rows are cards
                    role: "role"
                    DelegateChoice {
                        roleValue: "review"
                        ReviewCard { width: ListView.view.width; columnWidth: page.readableWidth }
                    }
                    DelegateChoice {
                        MessageBubble {
                            width: ListView.view.width
                            columnWidth: page.readableWidth
                            last: index === conversation.count - 1  // E13: "Answer again" on the last answer
                            onTextChanged: if (pending) conversation.positionViewAtEnd()
                            onEditRequested: (row, text) => page.startEdit(row, text)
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

            ColumnLayout {  // below the conversation, in the same column
                Layout.fillWidth: true
                Layout.maximumWidth: page.readableWidth
                Layout.alignment: Qt.AlignHCenter
                spacing: 0

                QQC2.Label {
                    Layout.fillWidth: true
                    Layout.leftMargin: Kirigami.Units.largeSpacing * 2
                    visible: echo.status !== ""
                    text: echo.status
                    wrapMode: Text.Wrap
                    opacity: 0.75
                }

                // --- picture add-on offer (E17) ---
                Kirigami.InlineMessage {
                    Layout.fillWidth: true
                    Layout.leftMargin: Kirigami.Units.largeSpacing * 2
                    Layout.rightMargin: Kirigami.Units.largeSpacing * 2
                    visible: echo.visionOffer !== ""
                    text: echo.visionOffer
                    actions: [
                        Kirigami.Action {
                            text: qsTr("Download")
                            icon.name: "download"
                            enabled: !echo.visionDownloading
                            onTriggered: echo.downloadPictureAddon()
                        },
                        Kirigami.Action {
                            text: qsTr("Pause")
                            icon.name: "media-playback-pause"
                            visible: echo.visionDownloading
                            onTriggered: echo.cancelPictureAddon()
                        }
                    ]
                }
                RowLayout {
                    Layout.fillWidth: true
                    Layout.leftMargin: Kirigami.Units.largeSpacing * 2
                    Layout.rightMargin: Kirigami.Units.largeSpacing * 2
                    visible: echo.visionDownloading
                    spacing: Kirigami.Units.largeSpacing
                    QQC2.BusyIndicator { running: echo.visionDownloading }
                    QQC2.ProgressBar {
                        Layout.fillWidth: true
                        value: echo.visionProgress
                    }
                }

                // --- attachments (E13): chips for the files going with the next question ---
                Flow {
                    Layout.fillWidth: true
                    Layout.leftMargin: Kirigami.Units.largeSpacing * 2
                    Layout.rightMargin: Kirigami.Units.largeSpacing * 2
                    visible: echo.pendingAttachments.length > 0
                    spacing: Kirigami.Units.smallSpacing
                    Repeater {
                        model: echo.pendingAttachments
                        Kirigami.Chip {
                            required property var modelData
                            required property int index
                            text: modelData.name
                            icon.name: modelData.picture ? "image-x-generic" : "mail-attachment"  // E17
                            checkable: false
                            closable: true
                            onRemoved: echo.removeAttachment(index)
                        }
                    }
                }

                // --- voice (E16): the mic indicator, shown whenever ECHO is listening ---
                Kirigami.InlineMessage {
                    Layout.fillWidth: true
                    Layout.leftMargin: Kirigami.Units.largeSpacing * 2
                    Layout.rightMargin: Kirigami.Units.largeSpacing * 2
                    visible: echo.voiceState !== ""
                    type: echo.listening ? Kirigami.MessageType.Error : Kirigami.MessageType.Information
                    icon.name: echo.listening ? "audio-input-microphone" : "view-refresh"
                    text: echo.listening ? qsTr("Listening… (up to 30 seconds; release or click the microphone to finish)")
                                         : qsTr("Writing down what you said…")
                }

                // --- cloud (E25): "Ask <provider> instead?" is only an offer; the card is the review ---
                Kirigami.InlineMessage {
                    id: cloudOffer
                    readonly property string provider: echo.cloud.ready.length > 0
                        ? echo.cloudSuggestion(composer.text, echo.busy) : ""
                    Layout.fillWidth: true
                    Layout.leftMargin: Kirigami.Units.largeSpacing * 2
                    Layout.rightMargin: Kirigami.Units.largeSpacing * 2
                    visible: provider !== "" || cloudNote.text !== ""
                    type: cloudNote.text !== "" ? Kirigami.MessageType.Warning : Kirigami.MessageType.Information
                    text: cloudNote.text !== "" ? cloudNote.text : qsTr("Ask %1 instead? You will see exactly what leaves before it is sent.").arg(provider)
                    actions: [
                        Kirigami.Action {
                            text: qsTr("Review")
                            icon.name: "cloud-upload"
                            visible: cloudOffer.provider !== "" && cloudNote.text === ""
                            onTriggered: page.askCloud()
                        },
                        Kirigami.Action {
                            text: qsTr("Dismiss")
                            icon.name: "dialog-close"
                            visible: cloudNote.text !== ""
                            onTriggered: cloudNote.text = ""
                        }
                    ]
                    QtObject { id: cloudNote; property string text: "" }
                }

                // --- editing one of the person's messages: Send replaces it and what follows ---
                Kirigami.InlineMessage {
                    Layout.fillWidth: true
                    Layout.leftMargin: Kirigami.Units.largeSpacing * 2
                    Layout.rightMargin: Kirigami.Units.largeSpacing * 2
                    visible: page.editingRow >= 0
                    icon.name: "document-edit"
                    text: qsTr("Editing message — sending replaces it and everything after it in this chat.")
                    actions: [
                        Kirigami.Action {
                            text: qsTr("Cancel")
                            icon.name: "dialog-cancel"
                            onTriggered: page.cancelEdit()
                        }
                    ]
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
                            Keys.onEscapePressed: page.editingRow >= 0 ? page.cancelEdit() : echo.stop()
                        }
                    }
                    QQC2.ToolButton {  // E13
                        icon.name: "mail-attachment"
                        enabled: !echo.busy
                        QQC2.ToolTip.text: qsTr("Attach a text, Markdown, code, PDF or picture file")
                        QQC2.ToolTip.visible: hovered
                        onClicked: fileDialog.open()
                    }
                    QQC2.ToolButton {  // voice (E16): hold to talk, or click to start and stop
                        id: micButton
                        property bool held: false
                        visible: echo.voiceAvailable
                        enabled: echo.voiceState !== "transcribing"
                        checked: echo.listening
                        icon.name: "audio-input-microphone"
                        QQC2.ToolTip.text: qsTr("Speak: hold to talk, or click to start and click again to finish")
                        QQC2.ToolTip.visible: hovered && !echo.listening
                        onPressAndHold: {
                            if (!page.voiceReady()) return
                            held = true
                            echo.startListening()
                        }
                        onReleased: if (held) { held = false; echo.stopListening() }
                        onClicked: {
                            if (echo.listening) echo.stopListening()
                            else if (page.voiceReady()) echo.startListening()
                        }
                    }
                    QQC2.ToolButton {  // cloud (E25): review a question for a provider; never sends by itself
                        visible: echo.cloud.ready.length > 0
                        enabled: composer.text.trim() !== ""
                        icon.name: "cloud-upload"
                        QQC2.ToolTip.text: qsTr("Ask cloud: review this question before it goes to your cloud provider")
                        QQC2.ToolTip.visible: hovered
                        onClicked: page.askCloud()
                    }
                    QQC2.Button {
                        icon.name: echo.busy ? "media-playback-stop" : "document-send"
                        text: echo.busy ? qsTr("Stop") : qsTr("Send")
                        enabled: echo.busy || composer.text.trim() !== "" || echo.pendingAttachments.length > 0
                        onClicked: echo.busy ? echo.stop() : page.submit()
                    }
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

    // --- voice (E16): the transcript is put in the composer to review, never sent by itself ---
    Connections {
        target: echo
        function onTranscribed(text) {
            composer.text = composer.text.trim() === "" ? text : composer.text + " " + text
            composer.cursorPosition = composer.length
            composer.forceActiveFocus()
        }
    }

    function voiceReady() {
        if (echo.speechModel.installed) return true
        speechModelDialog.open()
        return false
    }

    Kirigami.PromptDialog {
        id: speechModelDialog
        title: qsTr("Download the speech model?")
        subtitle: echo.speechModel.downloading
                  ? qsTr("Downloading… %1%").arg(Math.round(echo.speechModel.progress * 100))
                  : qsTr("To understand speech, ECHO needs %1 (%2, %3 licence). It is downloaded once and then runs on this computer; what you say never leaves it.")
                    .arg(echo.speechModel.name).arg(echo.speechModel.sizeText).arg(echo.speechModel.licence)
        standardButtons: Kirigami.Dialog.Ok | Kirigami.Dialog.Cancel
        onAccepted: echo.downloadSpeechModel()
    }

    // --- projects, rename, attachments (E13) -------------------------------------------
    function currentProjectName() {
        const p = echo.projects.find(p => p.id === echo.currentProject)
        return p ? p.name : ""
    }

    FileDialog {  // the desktop portal's file chooser
        id: fileDialog
        title: qsTr("Attach a file")
        nameFilters: [qsTr("Text, Markdown, code and PDF (*.txt *.md *.markdown *.pdf *.py *.js *.ts *.qml *.c *.h *.cpp *.rs *.go *.java *.sh *.json *.yaml *.yml *.toml *.csv *.html *.css *.xml)"),
                      qsTr("Pictures (*.png *.jpg *.jpeg *.webp)"),
                      qsTr("All files (*)")]
        onAccepted: echo.attach(selectedFile.toString())
    }

    // The webcam (E17): loaded only when the person opens it, so a missing QtMultimedia
    // leaves ChatPage working. The camera runs only while the panel exists.
    Loader {
        id: cameraLoader
        active: false
        source: "CameraPanel.qml"
        anchors.fill: parent
        z: 10
        onLoaded: item.closed.connect(() => cameraLoader.active = false)
    }

    Kirigami.PromptDialog {  // a name: new project, rename project, rename chat
        id: nameDialog
        property string mode
        property int target: -1
        title: mode === "newProject" ? qsTr("New project") : mode === "renameProject" ? qsTr("Rename project") : qsTr("Rename chat")
        standardButtons: Kirigami.Dialog.Ok | Kirigami.Dialog.Cancel
        function ask(newMode, id, current) {
            mode = newMode; target = id; nameField.text = current
            open(); nameField.forceActiveFocus(); nameField.selectAll()
        }
        onAccepted: {
            if (mode === "newProject") echo.createProject(nameField.text)
            else if (mode === "renameProject") echo.renameProject(target, nameField.text)
            else echo.renameChat(target, nameField.text)
        }
        QQC2.TextField {
            id: nameField
            onAccepted: nameDialog.accept()
        }
    }

    Kirigami.Dialog {
        id: instructionsDialog
        title: qsTr("Instructions for %1").arg(page.currentProjectName())
        standardButtons: Kirigami.Dialog.Save | Kirigami.Dialog.Cancel
        preferredWidth: Kirigami.Units.gridUnit * 28
        padding: Kirigami.Units.largeSpacing
        onOpened: {
            const p = echo.projects.find(p => p.id === echo.currentProject)
            instructionsField.text = p ? p.instructions : ""
        }
        onAccepted: echo.setProjectInstructions(echo.currentProject, instructionsField.text)
        ColumnLayout {
            QQC2.Label {
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                opacity: 0.75
                text: qsTr("ECHO reads these before every question in this project's chats.")
            }
            QQC2.TextArea {
                id: instructionsField
                Layout.fillWidth: true
                Layout.preferredHeight: Kirigami.Units.gridUnit * 10
                wrapMode: TextEdit.Wrap
                placeholderText: qsTr("For example: answer in British English and keep it short.")
            }
        }
    }

    Kirigami.PromptDialog {
        id: deleteProjectDialog
        title: qsTr("Delete %1?").arg(page.currentProjectName())
        subtitle: qsTr("Its chats stay, outside any project. Its instructions are deleted.")
        standardButtons: Kirigami.Dialog.Ok | Kirigami.Dialog.Cancel
        onAccepted: echo.deleteProject(echo.currentProject)
    }

    function askCloud() {  // cloud (E25): a review card in the chat, or why not
        const error = echo.askCloud(composer.text)
        cloudNote.text = error
        if (error === "") composer.clear()
    }

    function submit() {
        if (page.editingRow >= 0) {
            if (echo.editAndResend(page.editingRow, composer.text)) {  // refused: why is in the status
                page.editingRow = -1
                page.draftBeforeEdit = ""
                composer.clear()
            }
            return
        }
        if (echo.busy || (composer.text.trim() === "" && echo.pendingAttachments.length === 0)) return
        echo.send(composer.text)
        composer.clear()
    }

    // --- editing a sent message: its text in the composer until Send, Esc or Cancel ---
    property int editingRow: -1
    property string draftBeforeEdit: ""  // what the composer held; put back on Cancel
    function startEdit(row, text) {
        if (echo.busy) return
        if (page.editingRow < 0) page.draftBeforeEdit = composer.text
        page.editingRow = row
        composer.text = text
        composer.cursorPosition = composer.length
        composer.forceActiveFocus()
    }
    function cancelEdit() {
        if (page.editingRow < 0) return
        page.editingRow = -1
        composer.text = page.draftBeforeEdit
        page.draftBeforeEdit = ""
        composer.forceActiveFocus()
    }
    Connections {  // another chat (or a new one): the row being edited is not there
        target: echo
        function onCurrentConversationChanged() { page.cancelEdit() }
    }
}
