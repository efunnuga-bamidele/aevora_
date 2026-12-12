// Aevora Weather settings page: the city the weather is for. Right-click the widget > Configure Weather.
import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.kcmutils as KCM

KCM.SimpleKCM {
    property string cfg_city
    property string cfg_cityDefault: "Lagos"

    Kirigami.FormLayout {
        QQC2.TextField {
            Kirigami.FormData.label: i18n("City:")
            Layout.preferredWidth: Kirigami.Units.gridUnit * 16
            text: cfg_city
            placeholderText: "Lagos"
            onTextEdited: cfg_city = text.trim()
        }
        QQC2.Label {
            text: i18n("A city or town name, such as Lagos or London. Looked up on Open-Meteo.")
            wrapMode: Text.Wrap
            Layout.preferredWidth: Kirigami.Units.gridUnit * 16
            opacity: 0.7
        }
    }
}
