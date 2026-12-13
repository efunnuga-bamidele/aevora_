// Startup Apps in a small space (a panel or a sidebar cell): just its icon. Original Novrin work.
import QtQuick
import org.kde.kirigami as Kirigami
import org.kde.ksysguard.faces as Faces

Faces.SensorFace {
    contentItem: Kirigami.Icon {
        source: "system-run"
    }
}
