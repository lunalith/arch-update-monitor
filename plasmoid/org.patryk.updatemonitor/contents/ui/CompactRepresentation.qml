import QtQuick
import QtQuick.Controls as QQC2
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
    }
}
