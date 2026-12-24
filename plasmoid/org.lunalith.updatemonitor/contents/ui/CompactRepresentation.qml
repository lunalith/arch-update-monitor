import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Shapes
import org.kde.plasma.components as PlasmaComponents
import org.kde.kirigami as Kirigami

PlasmaComponents.ToolButton {
    id: compact

    required property var monitor

    display: QQC2.AbstractButton.IconOnly
    text: monitor.toolTipMainText
    opacity: monitor.dimWhenCurrent && monitor.checked && !monitor.checking
             && !monitor.updating && !monitor.attention && monitor.totalCount === 0 ? 0.4 : 1
    implicitWidth: glyph.width + Kirigami.Units.smallSpacing * 2
    implicitHeight: glyph.height + Kirigami.Units.smallSpacing
    onClicked: monitor.expanded = !monitor.expanded

    Image {
        id: glyph
        anchors.centerIn: parent
        width: Kirigami.Units.iconSizes.smallMedium
        height: width
        fillMode: Image.PreserveAspectFit
        source: compact.monitor.statusIcon

        Rectangle {
            anchors.top: glyph.top
            anchors.right: glyph.right
            width: Kirigami.Units.smallSpacing * 2
            height: width
            radius: height / 2
            visible: compact.monitor.hasAvailableUpdates && !compact.monitor.updating
            color: compact.monitor.accent
            border.color: Kirigami.Theme.backgroundColor
            border.width: 1
        }

        Rectangle {
            id: activityBadge
            anchors.top: glyph.top
            anchors.right: glyph.right
            anchors.topMargin: -Kirigami.Units.smallSpacing
            anchors.rightMargin: -Kirigami.Units.smallSpacing
            width: Kirigami.Units.iconSizes.small
            height: width
            radius: width / 2
            visible: compact.monitor.updating
            color: Kirigami.Theme.backgroundColor

            Shape {
                id: activityRing
                anchors.fill: parent

                ShapePath {
                    fillColor: "transparent"
                    strokeColor: "#2684d8"
                    strokeWidth: 2
                    capStyle: ShapePath.RoundCap

                    PathAngleArc {
                        centerX: activityRing.width / 2
                        centerY: activityRing.height / 2
                        radiusX: activityRing.width / 2 - 3
                        radiusY: radiusX
                        startAngle: 0
                        sweepAngle: 265
                    }
                }

                RotationAnimator on rotation {
                    from: 0
                    to: 360
                    duration: 1000
                    loops: Animation.Infinite
                    running: activityBadge.visible
                }
            }
        }
    }
}
