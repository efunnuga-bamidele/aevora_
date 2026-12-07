import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import QtMultimedia
import org.kde.kirigami as Kirigami

// The webcam (E17). ChatPage loads this only while the person has it open: the camera is
// active exactly as long as this panel exists, and the red "Camera on" label says so.
Rectangle {
    id: panel
    signal closed()
    color: Kirigami.Theme.backgroundColor

    CaptureSession {
        camera: Camera { active: true }
        imageCapture: ImageCapture {
            id: cap
            onImageSaved: (id, fileName) => {
                echo.attachCameraShot(fileName)
                panel.closed()
            }
        }
        videoOutput: preview
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: Kirigami.Units.largeSpacing * 2
        spacing: Kirigami.Units.largeSpacing

        RowLayout {
            spacing: Kirigami.Units.smallSpacing
            Rectangle {
                implicitWidth: Kirigami.Units.gridUnit
                implicitHeight: Kirigami.Units.gridUnit
                radius: width / 2
                color: "red"
            }
            QQC2.Label {
                text: qsTr("Camera on")
                font.bold: true
            }
        }

        VideoOutput {
            id: preview
            Layout.fillWidth: true
            Layout.fillHeight: true
        }

        RowLayout {
            Layout.alignment: Qt.AlignHCenter
            spacing: Kirigami.Units.largeSpacing
            QQC2.Button {
                text: qsTr("Take photo")
                icon.name: "camera-photo"
                enabled: cap.readyForCapture
                onClicked: cap.captureToFile(echo.cameraShotPath)
            }
            QQC2.Button {
                text: qsTr("Close")
                icon.name: "window-close"
                onClicked: panel.closed()
            }
        }
    }
}
