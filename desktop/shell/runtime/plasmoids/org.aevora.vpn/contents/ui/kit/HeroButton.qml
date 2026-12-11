// Aevora app kit: the big round primary button. A face in the accent colour, a soft glow of
// concentric circles around it and, while busy, a turning ring. Original Aevora work.
import QtQuick
import QtQuick.Shapes
import QtQuick.Templates as T
import org.kde.kirigami as Kirigami

T.AbstractButton {
    id: control

    property color accent: Kirigami.Theme.highlightColor
    property bool busy: false
    readonly property real diameter: Kirigami.Units.gridUnit * 5.5

    implicitWidth: diameter * 1.5
    implicitHeight: implicitWidth
    hoverEnabled: true
    Accessible.name: text

    background: Item {
        // The glow: three circles, larger and fainter outwards; brighter on hover, breathing while busy.
        Repeater {
            model: [{ size: 1.16, alpha: 0.2 }, { size: 1.32, alpha: 0.1 }, { size: 1.48, alpha: 0.05 }]
            delegate: Rectangle {
                required property var modelData
                anchors.centerIn: parent
                width: control.diameter * modelData.size * (control.busy ? breath.scale : 1)
                height: width
                radius: width / 2
                color: control.accent
                opacity: modelData.alpha * (control.hovered && control.enabled ? 1.5 : 1)
                Behavior on opacity { NumberAnimation { duration: Kirigami.Units.longDuration } }
            }
        }
        // The busy ring, just outside the face.
        Shape {
            id: ring
            anchors.centerIn: parent
            width: control.diameter + Kirigami.Units.gridUnit * 0.9
            height: width
            visible: control.busy
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
                fillColor: "transparent"
                strokeColor: control.accent
                strokeWidth: Kirigami.Units.gridUnit * 0.2
                capStyle: ShapePath.RoundCap
                PathAngleArc {
                    centerX: ring.width / 2; centerY: ring.height / 2
                    radiusX: ring.width / 2 - Kirigami.Units.gridUnit * 0.1; radiusY: radiusX
                    startAngle: -90; sweepAngle: 100
                }
            }
            RotationAnimator on rotation {
                from: 0; to: 360
                duration: 1200
                loops: Animation.Infinite
                running: control.busy && control.visible
            }
        }
        Rectangle {  // the face
            anchors.centerIn: parent
            width: control.diameter
            height: width
            radius: width / 2
            opacity: control.enabled || control.busy ? 1 : 0.5
            scale: control.pressed ? 0.96 : control.hovered && control.enabled ? 1.03 : 1
            Behavior on scale { NumberAnimation { duration: Kirigami.Units.shortDuration } }
            gradient: Gradient {
                GradientStop { position: 0; color: Qt.lighter(control.accent, 1.25) }
                GradientStop { position: 1; color: Qt.darker(control.accent, 1.2) }
            }
            border.width: 1
            border.color: Kirigami.ColorUtils.adjustColor(Qt.lighter(control.accent, 1.5), {"alpha": -110})
        }
    }

    contentItem: Item {
        Text {
            anchors.centerIn: parent
            width: control.diameter - Kirigami.Units.gridUnit
            horizontalAlignment: Text.AlignHCenter
            text: control.text
            elide: Text.ElideRight
            color: Kirigami.Theme.highlightedTextColor
            font.family: Kirigami.Theme.defaultFont.family
            font.pixelSize: Math.round(Kirigami.Units.gridUnit * 1.15)
            font.weight: Font.Bold
        }
    }

    // While busy the glow breathes in and out.
    QtObject {
        id: breath
        property real scale: 1
    }
    SequentialAnimation {
        running: control.busy && control.visible
        loops: Animation.Infinite
        NumberAnimation { target: breath; property: "scale"; from: 1; to: 1.06; duration: 900; easing.type: Easing.InOutSine }
        NumberAnimation { target: breath; property: "scale"; from: 1.06; to: 1; duration: 900; easing.type: Easing.InOutSine }
    }
}
