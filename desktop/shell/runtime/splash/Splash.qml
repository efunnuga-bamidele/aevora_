// Aevora start-up splash (KSplash): logo on Dusk background with a progress line.
import QtQuick

Rectangle {
    id: root
    color: "#171719"

    property int stage

    Image {
        id: logo
        anchors.centerIn: parent
        source: "images/aevora-boot-white.png"
        width: 128
        height: 128
        fillMode: Image.PreserveAspectFit
        smooth: true
    }

    Rectangle {
        id: track
        width: 180
        height: 4
        radius: 2
        color: "#303033"
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: logo.bottom
        anchors.topMargin: 48

        Rectangle {
            height: parent.height
            radius: 2
            color: "#7AA7FF"
            width: parent.width * Math.min(root.stage, 6) / 6
            Behavior on width {
                NumberAnimation { duration: 300 }
            }
        }
    }
}
