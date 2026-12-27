import QtQuick
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.plasma.components as PlasmaComponents

ColumnLayout {
    id: output

    required property var monitor

    RowLayout {
        Layout.fillWidth: true

        Kirigami.Heading {
            Layout.fillWidth: true
            level: 4
            text: output.monitor.translate("Update output")
        }
        PlasmaComponents.Label {
            text: {
                if (output.monitor.panelPending || output.monitor.panelRun.state === "running")
                    return output.monitor.translate("In progress");
                if (output.monitor.panelRun.state === "success")
                    return output.monitor.translate("Completed");
                if (output.monitor.panelRun.state === "failed")
                    return output.monitor.translate("Not completed");
                return "";
            }
            color: output.monitor.panelRun.state === "failed" ? Kirigami.Theme.negativeTextColor : Kirigami.Theme.textColor
        }
        PlasmaComponents.Button {
            visible: output.monitor.panelRun.state === "failed" && !output.monitor.updating
            text: output.monitor.translate("Konsole")
            onClicked: output.monitor.runUpdate(output.monitor.panelRun.kind, output.monitor.panelRun.target || "")
        }
    }

    PlasmaComponents.ScrollView {
        id: scroll
        Layout.fillWidth: true
        Layout.fillHeight: true
        clip: true
        contentWidth: availableWidth

        Flickable {
            id: viewport
            property real previousContentHeight: 0
            contentWidth: width
            contentHeight: log.implicitHeight
            boundsBehavior: Flickable.StopAtBounds

            onContentHeightChanged: {
                if (!dragging && !log.selectedText && contentY + height >= previousContentHeight - 24)
                    Qt.callLater(() => {
                        contentY = Math.max(0, contentHeight - height);
                    });
                previousContentHeight = contentHeight;
            }

            TextEdit {
                id: log
                width: viewport.width
                readOnly: true
                selectByMouse: true
                textFormat: TextEdit.PlainText
                wrapMode: TextEdit.Wrap
                font: Kirigami.Theme.fixedWidthFont
                color: Kirigami.Theme.textColor
                text: output.monitor.panelRun.log || output.monitor.translate("Waiting for results or the system authorization dialog…")
            }
        }
    }
}
