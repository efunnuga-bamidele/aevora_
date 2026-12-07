// Aevora Today settings page: up to three world clocks, one IANA time zone per line
// (for example Europe/London). Right-click the widget > Configure Today.
import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.kcmutils as KCM

KCM.SimpleKCM {
    property var cfg_worldZones: []
    property var cfg_worldZonesDefault: ["Europe/London", "America/New_York", "Africa/Lagos"]

    Kirigami.FormLayout {
        QQC2.TextArea {
            id: zones
            Kirigami.FormData.label: i18n("World clocks:")
            Layout.preferredWidth: Kirigami.Units.gridUnit * 16
            Layout.preferredHeight: Kirigami.Units.gridUnit * 5
            text: cfg_worldZones.join("\n")
            onTextChanged: cfg_worldZones = text.split("\n").map(z => z.trim()).filter(z => z !== "").slice(0, 3)
        }
        QQC2.Label {
            text: i18n("One time zone per line, up to three, such as Europe/London or Asia/Tokyo.")
            wrapMode: Text.Wrap
            Layout.preferredWidth: Kirigami.Units.gridUnit * 16
            opacity: 0.7
        }
    }
}
