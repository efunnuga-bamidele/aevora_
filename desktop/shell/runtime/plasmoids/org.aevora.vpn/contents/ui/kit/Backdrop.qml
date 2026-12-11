// Aevora app kit: the window's deep gradient with two soft glows of the accent colour. Made from
// the theme's background colour, so it is deep in dark looks and airy in light ones.
// Original Aevora work.
import QtQuick
import QtQuick.Shapes
import org.kde.kirigami as Kirigami

Rectangle {
    id: backdrop

    property color accent: Kirigami.Theme.highlightColor
    property color secondAccent: Kirigami.Theme.visitedLinkColor
    readonly property bool dark: Kirigami.ColorUtils.brightnessForColor(Kirigami.Theme.backgroundColor)
        === Kirigami.ColorUtils.Dark
    readonly property color base: Kirigami.Theme.backgroundColor

    clip: true
    gradient: Gradient {
        GradientStop {
            position: 0
            color: backdrop.dark ? Kirigami.ColorUtils.tintWithAlpha(Qt.darker(backdrop.base, 1.1), backdrop.accent, 0.12)
                                 : Kirigami.ColorUtils.tintWithAlpha(Qt.lighter(backdrop.base, 1.03), backdrop.accent, 0.07)
        }
        GradientStop {
            position: 1
            color: backdrop.dark ? Qt.darker(backdrop.base, 1.7)
                                 : Kirigami.ColorUtils.tintWithAlpha(Qt.darker(backdrop.base, 1.05), backdrop.secondAccent, 0.05)
        }
    }

    // A soft round glow: a radial gradient from the colour to nothing.
    component Glow: Shape {
        id: glow
        property color tint
        property real strength
        width: backdrop.width * 0.8
        height: width
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            strokeWidth: -1
            fillGradient: RadialGradient {
                centerX: glow.width / 2; centerY: glow.height / 2; centerRadius: glow.width / 2
                focalX: centerX; focalY: centerY
                GradientStop {
                    position: 0
                    color: Kirigami.ColorUtils.adjustColor(glow.tint, {"alpha": -255 + Math.round(255 * glow.strength)})
                }
                GradientStop { position: 1; color: Kirigami.ColorUtils.adjustColor(glow.tint, {"alpha": -255}) }
            }
            startX: 0; startY: 0
            PathLine { x: glow.width; y: 0 }
            PathLine { x: glow.width; y: glow.height }
            PathLine { x: 0; y: glow.height }
            PathLine { x: 0; y: 0 }
        }
    }
    Glow {
        tint: backdrop.accent
        strength: backdrop.dark ? 0.22 : 0.14
        x: backdrop.width - width * 0.55
        y: -height * 0.45
    }
    Glow {
        tint: backdrop.secondAccent
        strength: backdrop.dark ? 0.12 : 0.08
        x: -width * 0.35
        y: backdrop.height - height * 0.45
    }
}
