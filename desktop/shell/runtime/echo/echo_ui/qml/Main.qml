import QtQuick
import QtQuick.Window
import org.kde.kirigami as Kirigami

Kirigami.ApplicationWindow {
    id: root
    title: "ECHO"
    width: Kirigami.Units.gridUnit * 56
    height: Kirigami.Units.gridUnit * 38
    minimumWidth: Kirigami.Units.gridUnit * 30
    minimumHeight: Kirigami.Units.gridUnit * 22

    pageStack.initialPage: ChatPage {
        onOpenLibrary: root.pageStack.layers.push(libraryPage)
        onOpenGuardian: root.pageStack.layers.push(guardianPage)  // E11
    }

    // --- E11 Guardian: its page, and Esc anywhere in the window is the kill switch ---
    Component {
        id: guardianPage
        GuardianPage {}
    }
    Shortcut {
        sequence: "Esc"
        onActivated: echo.stop()
    }
    // --- end E11 ---

    Component {
        id: libraryPage
        LibraryPage {}
    }

    Component {
        id: firstRunPage
        FirstRunPage {
            onOpenLibrary: root.pageStack.layers.push(libraryPage)
        }
    }

    Component.onCompleted: if (echo.firstRun) pageStack.layers.push(firstRunPage)

    Connections {
        target: echo
        function onAskRequested(question) {  // ECHO was opened again: come forward
            if (root.visibility === Window.Minimized) root.showNormal()
            root.raise()
            root.requestActivate()
        }
        function onFirstRunChanged() {
            if (!echo.firstRun) {
                while (root.pageStack.layers.depth > 1) root.pageStack.layers.pop()
            }
        }
    }
}
