pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Layouts
import org.kde.plasma.components as PlasmaComponents
import org.kde.kirigami as Kirigami

Item {
    id: page

    required property var monitor
    property bool confirmAutomatic: false
    property bool showOutput: monitor.panelPending || monitor.panelRun.state === "running"
    property string pendingUpdate: ""
    readonly property var category: monitor.categories[Math.max(0, tabs.currentIndex)]
    readonly property var sourceData: monitor.source(category.key)
    readonly property var packages: monitor.items(category.key)
    readonly property color accent: monitor.accent
    readonly property color surface: Qt.tint(Kirigami.Theme.backgroundColor, monitor.tint(Kirigami.Theme.textColor, 0.045))
    readonly property color edge: monitor.tint(Kirigami.Theme.textColor, 0.14)
    readonly property string errorText: monitor.actionError || monitor.statusError || monitor.checkError
    readonly property string lastText: {
        const last = monitor.last;
        switch (last.state) {
        case "success":
            return page.monitor.translate("Last scheduled update: completed • %1", monitor.timeText(last.finished));
        case "warning":
            return page.monitor.translate("Last scheduled update: partially failed • %1", last.message || "");
        case "failed":
            return page.monitor.translate("Last scheduled update: failed • %1", last.message || "");
        default:
            return "";
        }
    }

    Layout.minimumWidth: Kirigami.Units.gridUnit * 24
    Layout.minimumHeight: Kirigami.Units.gridUnit * 25
    Layout.preferredWidth: Kirigami.Units.gridUnit * 28
    Layout.preferredHeight: Kirigami.Units.gridUnit * 35

    function chooseUpdate(kind, target) {
        if (kind === "aur" || ((kind === "official" || kind === "all") && !monitor.systemState.panel_supported)) {
            monitor.runUpdate(kind, target);
        } else if (kind === "official" || kind === "all") {
            pendingUpdate = kind;
        } else {
            showOutput = true;
            monitor.runPanelUpdate(kind, target);
        }
    }

    function canUpdatePackage(kind, target) {
        const source = monitor.source(kind);
        return kind !== "official" && !monitor.updating && !monitor.checkError
            && (!monitor.pacmanLock || kind === "flatpak_system" || kind === "flatpak_user")
            && source.state === "ok" && source.items.some(item => (item.target || item.name) === target);
    }

    function showPackageDetails(kind, item) {
        packageDetails.kind = kind;
        packageDetails.selected = item;
        monitor.requestDetails(kind, packageDetails.target);
        packageDetails.open();
    }

    QQC2.Dialog {
        id: packageDetails

        property string kind: ""
        property var selected: null
        readonly property string target: selected?.target || selected?.name || ""

        parent: page
        anchors.centerIn: parent
        width: page.width - 2 * Kirigami.Units.largeSpacing
        height: Math.min(page.height - 2 * Kirigami.Units.largeSpacing, Kirigami.Units.gridUnit * 27)
        title: page.monitor.translate("Package details")
        modal: true
        focus: true
        onClosed: page.monitor.clearDetails()

        contentItem: ColumnLayout {
            spacing: Kirigami.Units.smallSpacing

            Kirigami.Heading {
                Layout.fillWidth: true
                level: 3
                text: packageDetails.selected?.name || ""
                textFormat: Text.PlainText
                wrapMode: Text.WrapAnywhere
            }
            QQC2.Label {
                Layout.fillWidth: true
                text: [packageDetails.selected?.scope, packageDetails.selected?.stale ? page.monitor.translate("Unconfirmed") : "",
                       packageDetails.selected?.detail].filter(Boolean).join(" • ")
                textFormat: Text.PlainText
                wrapMode: Text.Wrap
            }
            QQC2.Label {
                Layout.fillWidth: true
                visible: packageDetails.kind === "aur"
                text: page.monitor.translate("Run a full pacman upgrade first, then review AUR changes in the terminal.")
                wrapMode: Text.Wrap
            }
            QQC2.ScrollView {
                Layout.fillWidth: true
                Layout.fillHeight: true
                contentWidth: availableWidth
                clip: true

                QQC2.TextArea {
                    readOnly: true
                    selectByMouse: true
                    textFormat: TextEdit.PlainText
                    wrapMode: TextEdit.Wrap
                    text: page.monitor.detailsRequest ? page.monitor.translate("Loading package details…")
                        : page.monitor.detailsError ? page.monitor.translate("Could not load package details: %1", page.monitor.detailsError)
                        : page.monitor.detailsText
                }
            }
        }
        footer: QQC2.DialogButtonBox {
            QQC2.Button {
                text: page.monitor.translate("Close")
                QQC2.DialogButtonBox.buttonRole: QQC2.DialogButtonBox.RejectRole
            }
            QQC2.Button {
                text: page.monitor.translate("Update this package")
                visible: packageDetails.kind !== "official"
                enabled: page.canUpdatePackage(packageDetails.kind, packageDetails.target)
                QQC2.DialogButtonBox.buttonRole: QQC2.DialogButtonBox.ActionRole
                onClicked: {
                    packageDetails.close();
                    page.chooseUpdate(packageDetails.kind, packageDetails.target);
                }
            }
        }
    }

    component Surface: Rectangle {
        radius: Kirigami.Units.smallSpacing * 2
        color: page.surface
        border.color: page.edge
    }

    ColumnLayout {
        anchors.fill: parent
        anchors.margins: Kirigami.Units.largeSpacing
        spacing: Kirigami.Units.largeSpacing

        Rectangle {
            Layout.fillWidth: true
            implicitHeight: hero.implicitHeight + 2 * Kirigami.Units.largeSpacing
            radius: Kirigami.Units.smallSpacing * 2
            border.color: page.monitor.tint(page.accent, 0.55)
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop {
                    position: 0
                    color: Qt.tint(page.surface, page.monitor.tint(page.accent, 0.23))
                }
                GradientStop {
                    position: 1
                    color: page.surface
                }
            }

            RowLayout {
                id: hero
                anchors.fill: parent
                anchors.margins: Kirigami.Units.largeSpacing
                spacing: Kirigami.Units.largeSpacing

                Rectangle {
                    Layout.preferredWidth: Kirigami.Units.gridUnit * 2.4
                    Layout.preferredHeight: Layout.preferredWidth
                    radius: Kirigami.Units.smallSpacing * 2
                    color: Kirigami.Theme.backgroundColor
                    border.color: page.accent

                    Image {
                        anchors.centerIn: parent
                        width: Kirigami.Units.iconSizes.medium
                        height: width
                        fillMode: Image.PreserveAspectFit
                        source: page.monitor.statusIcon
                    }
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: Kirigami.Units.smallSpacing / 2
                    Kirigami.Heading {
                        Layout.fillWidth: true
                        level: 2
                        text: page.monitor.translate("System Updates")
                        elide: Text.ElideRight
                    }
                    PlasmaComponents.Label {
                        Layout.fillWidth: true
                        text: page.monitor.toolTipMainText
                        elide: Text.ElideRight
                    }
                }
                PlasmaComponents.BusyIndicator {
                    visible: running
                    running: page.monitor.checking || page.monitor.updating
                    Layout.preferredWidth: Kirigami.Units.iconSizes.smallMedium
                    Layout.preferredHeight: Kirigami.Units.iconSizes.smallMedium
                }
                PlasmaComponents.ToolButton {
                    icon.source: page.monitor.refreshIcon
                    icon.color: "white"
                    text: page.monitor.translate("Check for updates")
                    display: PlasmaComponents.ToolButton.IconOnly
                    enabled: !page.monitor.checking && !page.monitor.updating
                    onClicked: page.monitor.refresh()
                    PlasmaComponents.ToolTip.text: text
                    PlasmaComponents.ToolTip.visible: hovered
                }
            }
        }

        PlasmaComponents.Label {
            Layout.fillWidth: true
            visible: text !== ""
            text: page.errorText
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
            maximumLineCount: 2
            elide: Text.ElideRight
            color: Kirigami.Theme.negativeTextColor
        }
        Kirigami.InlineMessage {
            Layout.fillWidth: true
            visible: page.monitor.pacmanLock
            type: Kirigami.MessageType.Warning
            text: page.monitor.translate("The pacman database is locked (db.lck), but no pacman process was found. If an update was interrupted, check its result and the initramfs before restarting.")
        }
        Kirigami.InlineMessage {
            Layout.fillWidth: true
            visible: page.monitor.reboot
            type: Kirigami.MessageType.Warning
            text: page.monitor.translate("The running kernel's modules are missing. Restart only after confirming that the update, including the initramfs build, finished without errors.")
        }

        QQC2.TabBar {
            id: tabs
            Layout.fillWidth: true
            implicitWidth: 0
            padding: 0
            spacing: Kirigami.Units.largeSpacing
            background: Item {}

            contentItem: ListView {
                implicitHeight: currentItem?.implicitHeight || 0
                model: tabs.contentModel
                currentIndex: tabs.currentIndex
                orientation: ListView.Horizontal
                spacing: tabs.spacing
                interactive: false
            }

            Repeater {
                model: page.monitor.categories
                delegate: QQC2.TabButton {
                    id: tab
                    required property var modelData
                    readonly property string title: page.monitor.translate(modelData.label)
                    readonly property var source: page.monitor.source(modelData.key)
                    readonly property int count: page.monitor.items(modelData.key).length
                    readonly property string countText: source?.state === "ok" ? String(count) : source?.state === "error" ? (count ? page.monitor.translate("%1*", count) : "!") : "—"

                    text: page.monitor.translate("%1 (%2)", title, countText)
                    hoverEnabled: true
                    padding: Kirigami.Units.smallSpacing
                    width: Math.max(0, (tabs.availableWidth - (tabs.count - 1) * tabs.spacing) / Math.max(1, tabs.count))
                    implicitHeight: Math.max(implicitContentHeight + 2 * padding, Kirigami.Units.gridUnit * 3.25)
                    background: Rectangle {
                        radius: Kirigami.Units.smallSpacing * 2
                        color: tab.checked ? Qt.tint(page.surface, page.monitor.tint(page.accent, 0.20)) : tab.hovered ? page.surface : "transparent"
                        border.color: tab.checked || tab.visualFocus ? page.accent : page.edge
                    }
                    contentItem: ColumnLayout {
                        spacing: Kirigami.Units.smallSpacing / 2

                        PlasmaComponents.Label {
                            Layout.fillWidth: true
                            horizontalAlignment: Text.AlignHCenter
                            text: tab.countText
                            font.bold: true
                            color: tab.source?.state === "error" ? Kirigami.Theme.negativeTextColor : Kirigami.Theme.textColor
                        }
                        PlasmaComponents.Label {
                            Layout.fillWidth: true
                            horizontalAlignment: Text.AlignHCenter
                            verticalAlignment: Text.AlignVCenter
                            text: tab.title
                            font: Kirigami.Theme.smallFont
                            elide: Text.ElideRight
                        }
                    }
                }
            }
        }

        StackLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.minimumHeight: Kirigami.Units.gridUnit * 6
            currentIndex: page.showOutput ? 1 : 0

            Surface {
                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: Kirigami.Units.largeSpacing
                    spacing: Kirigami.Units.smallSpacing

                    RowLayout {
                        Layout.fillWidth: true

                        Kirigami.Heading {
                            Layout.fillWidth: true
                            level: 4
                            text: page.monitor.translate(page.category.label)
                            elide: Text.ElideRight
                        }
                        PlasmaComponents.Button {
                            icon.source: page.monitor.updateIcon
                            icon.color: "white"
                            text: page.category.key === "flatpak" ? page.monitor.translate("Update Flatpak") : page.monitor.translate("Update source")
                            enabled: !page.monitor.updating && (!page.monitor.pacmanLock || page.category.key === "flatpak") && page.sourceData.state !== "disabled"
                            onClicked: page.chooseUpdate(page.category.key, "")
                        }
                    }
                    PlasmaComponents.Label {
                        Layout.fillWidth: true
                        text: page.category.key === "official" ? page.monitor.translate("Packages from official repositories are updated together.") : page.category.key === "aur" ? page.monitor.translate("Run a full pacman upgrade first, then review AUR changes in the terminal.") : page.monitor.translate("Combined list of system and user installations.")
                        font: Kirigami.Theme.smallFont
                        wrapMode: Text.WordWrap
                    }
                    Repeater {
                        model: page.sourceData.errors || (page.sourceData.state === "error"
                            ? [page.monitor.translate("Source error: %1", page.sourceData.message || "")] : [])
                        delegate: PlasmaComponents.Label {
                            required property string modelData
                            Layout.fillWidth: true
                            text: modelData
                            textFormat: Text.PlainText
                            wrapMode: Text.Wrap
                            maximumLineCount: 2
                            elide: Text.ElideRight
                            color: Kirigami.Theme.negativeTextColor
                        }
                    }

                    Item {
                        Layout.fillWidth: true
                        Layout.fillHeight: true

                        PlasmaComponents.ScrollView {
                            id: scroll
                            anchors.fill: parent
                            visible: page.packages.length > 0
                            clip: true
                            contentWidth: availableWidth

                            ListView {
                                model: page.packages
                                boundsBehavior: Flickable.StopAtBounds
                                reuseItems: true
                                delegate: QQC2.ItemDelegate {
                                    id: row
                                    required property int index
                                    required property var modelData
                                    readonly property string sourceKey: modelData.source || page.category.key
                                    width: scroll.availableWidth
                                    implicitHeight: rowContent.implicitHeight + topPadding + bottomPadding
                                    padding: Kirigami.Units.smallSpacing
                                    text: modelData.name
                                    onClicked: page.showPackageDetails(sourceKey, modelData)
                                    background: Rectangle {
                                        radius: Kirigami.Units.smallSpacing
                                        color: row.hovered || row.visualFocus ? page.monitor.tint(page.accent, 0.16)
                                            : row.index % 2 ? "transparent" : page.monitor.tint(Kirigami.Theme.textColor, 0.045)
                                    }

                                    contentItem: RowLayout {
                                        id: rowContent

                                        Item {
                                            Layout.preferredWidth: Kirigami.Units.iconSizes.smallMedium
                                            Layout.preferredHeight: Layout.preferredWidth

                                            Kirigami.Icon {
                                                anchors.fill: parent
                                                visible: appIcon.status !== Kirigami.Icon.Ready || !row.modelData.icon
                                                source: Qt.resolvedUrl("../images/package.svg")
                                                isMask: true
                                                color: Kirigami.Theme.textColor
                                            }
                                            Kirigami.Icon {
                                                id: appIcon
                                                anchors.fill: parent
                                                source: row.modelData.icon || ""
                                                fallback: ""
                                            }
                                        }

                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 0
                                            PlasmaComponents.Label {
                                                Layout.fillWidth: true
                                                text: row.text
                                                textFormat: Text.PlainText
                                                elide: Text.ElideRight
                                            }
                                            PlasmaComponents.Label {
                                                Layout.fillWidth: true
                                                text: [row.modelData.scope, row.modelData.stale ? page.monitor.translate("Unconfirmed") : "",
                                                       row.modelData.detail].filter(Boolean).join(" • ")
                                                textFormat: Text.PlainText
                                                font: Kirigami.Theme.smallFont
                                                opacity: 0.8
                                                elide: Text.ElideRight
                                            }
                                        }
                                        PlasmaComponents.ToolButton {
                                            visible: page.category.key !== "official"
                                            enabled: page.canUpdatePackage(row.sourceKey, row.modelData.target || row.modelData.name)
                                            icon.source: page.monitor.updateIcon
                                            icon.color: "white"
                                            text: row.modelData.scope
                                                ? page.monitor.translate("Update %1 (%2)", row.modelData.name, row.modelData.scope)
                                                : page.monitor.translate("Update %1", row.modelData.name)
                                            display: PlasmaComponents.ToolButton.IconOnly
                                            onClicked: page.chooseUpdate(row.sourceKey, row.modelData.target || row.modelData.name)
                                            PlasmaComponents.ToolTip.text: text
                                            PlasmaComponents.ToolTip.visible: hovered
                                        }
                                    }
                                }
                            }
                        }
                        PlasmaComponents.Label {
                            anchors.centerIn: parent
                            width: parent.width
                            visible: page.packages.length === 0
                            horizontalAlignment: Text.AlignHCenter
                            wrapMode: Text.WordWrap
                            opacity: 0.8
                            text: {
                                switch (page.sourceData.state) {
                                case "ok":
                                    return page.monitor.translate("No updates from this source.");
                                case "disabled":
                                    return page.monitor.translate("The package manager for this source is not installed.");
                                case "error":
                                    return page.monitor.translate("The package list is unavailable.");
                                default:
                                    return page.monitor.checking ? page.monitor.translate("Checking packages…") : page.monitor.translate("No data yet.");
                                }
                            }
                        }
                    }
                    PlasmaComponents.Label {
                        Layout.fillWidth: true
                        visible: !!page.sourceData.checked
                        text: page.sourceData.state === "error" || page.monitor.checkError ? page.monitor.translate("Last successful check: %1", page.monitor.timeText(page.sourceData.checked)) : page.monitor.translate("Checked: %1", page.monitor.timeText(page.sourceData.checked))
                        font: Kirigami.Theme.smallFont
                        opacity: 0.8
                    }
                }
            }

            Surface {
                PanelOutput {
                    anchors.fill: parent
                    anchors.margins: Kirigami.Units.largeSpacing
                    monitor: page.monitor
                }
            }
        }

        ColumnLayout {
            Layout.fillWidth: true
            visible: page.pendingUpdate !== ""
            PlasmaComponents.Label {
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                text: page.pendingUpdate === "all" ? page.monitor.translate("In the widget: pacman and Flatpak without package prompts. Open Konsole to review AUR as part of the update.") : page.monitor.translate("In the widget: a full pacman upgrade without package prompts, after a Timeshift snapshot. Use Konsole to answer prompts.")
            }
            RowLayout {
                Layout.alignment: Qt.AlignRight
                PlasmaComponents.Button {
                    text: page.monitor.translate("Cancel")
                    onClicked: page.pendingUpdate = ""
                }
                PlasmaComponents.Button {
                    text: page.pendingUpdate === "all" ? page.monitor.translate("Update all with AUR in Konsole") : page.monitor.translate("Konsole")
                    enabled: !page.monitor.updating && !page.monitor.pacmanLock
                    onClicked: {
                        const kind = page.pendingUpdate;
                        page.pendingUpdate = "";
                        page.monitor.runUpdate(kind, "");
                    }
                }
                PlasmaComponents.Button {
                    text: page.monitor.translate("Run in widget")
                    enabled: !page.monitor.updating && !page.monitor.pacmanLock
                    onClicked: {
                        const kind = page.pendingUpdate;
                        page.pendingUpdate = "";
                        page.showOutput = true;
                        page.monitor.runPanelUpdate(kind, "");
                    }
                }
            }
        }

        RowLayout {
            Layout.fillWidth: true
            QQC2.Button {
                id: updateAll
                Layout.fillWidth: true
                text: page.monitor.translate("Update all")
                enabled: !page.monitor.updating && !page.monitor.pacmanLock
                hoverEnabled: true
                padding: Kirigami.Units.largeSpacing
                background: Rectangle {
                    radius: Kirigami.Units.smallSpacing * 2
                    color: !updateAll.enabled ? page.surface : updateAll.down ? Qt.tint(page.accent, page.monitor.tint(page.monitor.accentText, 0.17)) : updateAll.hovered ? Qt.tint(page.accent, page.monitor.tint(page.monitor.accentText, 0.09)) : page.accent
                    border.color: updateAll.visualFocus ? page.monitor.accentText : updateAll.enabled ? page.accent : page.edge
                }
                contentItem: PlasmaComponents.Label {
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                    color: updateAll.enabled ? page.monitor.accentText : Kirigami.Theme.disabledTextColor
                    text: updateAll.text
                    font.bold: true
                }
                onClicked: page.chooseUpdate("all", "")
            }
            PlasmaComponents.Button {
                visible: page.showOutput || page.monitor.panelPending || !!page.monitor.panelRun.state
                text: page.showOutput ? page.monitor.translate("Packages") : page.monitor.translate("Output")
                onClicked: page.showOutput = !page.showOutput
            }
            PlasmaComponents.Button {
                icon.source: page.monitor.logIcon
                icon.color: "white"
                text: page.monitor.translate("Journal")
                onClicked: page.monitor.showLog()
            }
        }

        Surface {
            Layout.fillWidth: true
            implicitHeight: automation.implicitHeight + Kirigami.Units.largeSpacing * 2

            ColumnLayout {
                id: automation
                anchors.fill: parent
                anchors.margins: Kirigami.Units.largeSpacing
                spacing: Kirigami.Units.smallSpacing

                RowLayout {
                    Layout.fillWidth: true
                    PlasmaComponents.Label {
                        Layout.fillWidth: true
                        text: page.monitor.translate("Scheduled system updates")
                        font.bold: true
                    }
                    Rectangle {
                        implicitWidth: modeLabel.implicitWidth + Kirigami.Units.smallSpacing * 3
                        implicitHeight: modeLabel.implicitHeight + Kirigami.Units.smallSpacing
                        radius: height / 2
                        color: page.monitor.automatic ? page.accent : page.monitor.tint(Kirigami.Theme.textColor, 0.09)

                        PlasmaComponents.Label {
                            id: modeLabel
                            anchors.centerIn: parent
                            font: Kirigami.Theme.smallFont
                            color: page.monitor.automatic ? page.monitor.accentText : Kirigami.Theme.textColor
                            text: page.monitor.automatic ? page.monitor.translate("Enabled") : page.monitor.translate("Disabled")
                        }
                    }
                    PlasmaComponents.Button {
                        enabled: page.monitor.canToggle && !page.confirmAutomatic
                        text: page.monitor.automatic ? page.monitor.translate("Disable") : page.monitor.translate("Enable…")
                        onClicked: {
                            if (page.monitor.automatic)
                                page.monitor.setAutomatic(false);
                            else
                                page.confirmAutomatic = true;
                        }
                    }
                }

                RowLayout {
                    Layout.fillWidth: true

                    PlasmaComponents.Label {
                        Layout.fillWidth: true
                        wrapMode: Text.WordWrap
                        font: Kirigami.Theme.smallFont
                        text: !page.monitor.systemState.installed ? (page.monitor.automatic ? page.monitor.translate("A legacy scheduler is active. Migrate the service first.") : page.monitor.translate("Scheduled updates require the system service.")) : page.confirmAutomatic ? page.monitor.translate("Daily from 13:00 to 13:45: pacman and Flatpak, no AUR. Enabling may start a missed update.") : page.monitor.automatic && page.monitor.systemState.next ? page.monitor.translate("Next scheduled update: %1 • AUR is always manual.", page.monitor.timeText(page.monitor.systemState.next)) : page.monitor.translate("The schedule covers pacman and Flatpak. Disabling it does not prevent manual updates.")
                    }
                    PlasmaComponents.Button {
                        text: page.monitor.translate("Timeshift snapshots")
                        enabled: !page.monitor.updating
                        onClicked: page.monitor.openTimeshift()
                        PlasmaComponents.ToolTip.text: page.monitor.translate("Open Timeshift. Set the number of snapshots in Settings → Schedule.")
                        PlasmaComponents.ToolTip.visible: hovered
                    }
                }
                RowLayout {
                    Layout.alignment: Qt.AlignRight
                    visible: page.confirmAutomatic
                    PlasmaComponents.Button {
                        text: page.monitor.translate("Cancel")
                        onClicked: page.confirmAutomatic = false
                    }
                    PlasmaComponents.Button {
                        text: page.monitor.translate("Confirm enabling")
                        enabled: page.monitor.canToggle && !page.monitor.automatic
                        onClicked: {
                            page.confirmAutomatic = false;
                            page.monitor.setAutomatic(true);
                        }
                    }
                }
                PlasmaComponents.Label {
                    Layout.fillWidth: true
                    visible: text !== ""
                    text: page.lastText
                    textFormat: Text.PlainText
                    wrapMode: Text.Wrap
                    maximumLineCount: 2
                    elide: Text.ElideRight
                    font: Kirigami.Theme.smallFont
                }
            }
        }

    }
}
