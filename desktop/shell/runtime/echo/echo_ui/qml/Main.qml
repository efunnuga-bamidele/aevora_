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
        onOpenSettings: root.pageStack.layers.push(settingsPage)  // E14
    }

    Component {
        id: libraryPage
        LibraryPage {}
    }

    Component {  // E14
        id: settingsPage
        SettingsPage {}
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
