// Aevora Dock settings (R8-4, Dele 6 Dec): one page, like macOS's Dock settings.
import QtQuick
import org.kde.plasma.configuration

ConfigModel {
    ConfigCategory {
        name: i18n("Dock")
        icon: "preferences-desktop"
        source: "configDock.qml"
    }
}
