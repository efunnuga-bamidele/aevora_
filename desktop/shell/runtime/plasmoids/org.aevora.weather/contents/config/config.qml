// Aevora Weather settings: the place (search, or "Use my location").
import QtQuick
import org.kde.plasma.configuration

ConfigModel {
    ConfigCategory {
        name: i18n("Location")
        icon: "mark-location"
        source: "configWeather.qml"
    }
}
