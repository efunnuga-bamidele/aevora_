// Aevora Today settings: the world clocks.
import QtQuick
import org.kde.plasma.configuration

ConfigModel {
    ConfigCategory {
        name: i18n("World clocks")
        icon: "preferences-system-time"
        source: "configToday.qml"
    }
}
