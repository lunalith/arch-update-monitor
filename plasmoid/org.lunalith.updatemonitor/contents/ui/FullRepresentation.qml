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
            return i18n("Ostatni automat: zakończony • %1", monitor.timeText(last.finished));
        case "warning":
            return i18n("Ostatni automat: częściowo nieudany • %1", last.message || "");
        case "failed":
            return i18n("Ostatni automat: błąd • %1", last.message || "");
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
                        text: i18n("Aktualizacje systemu")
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
                    text: i18n("Sprawdź aktualizacje")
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
            text: i18n("Baza pacmana jest zablokowana (db.lck), ale nie wykryto procesu pacman. Jeśli aktualizacja została przerwana, przed restartem sprawdź jej wynik i stan initramfs.")
        }
        Kirigami.InlineMessage {
            Layout.fillWidth: true
            visible: page.monitor.reboot
            type: Kirigami.MessageType.Warning
            text: i18n("Brak modułów uruchomionego jądra. Zrestartuj system dopiero po potwierdzeniu, że aktualizacja, w tym budowanie initramfs, zakończyła się bez błędów.")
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
                    readonly property var source: page.monitor.source(modelData.key)
                    readonly property int count: page.monitor.items(modelData.key).length
                    readonly property string countText: source?.state === "ok" ? String(count) : source?.state === "error" ? (count ? i18n("%1*", count) : "!") : "—"

                    text: i18n("%1 (%2)", modelData.label, countText)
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
                            text: tab.modelData.label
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
                            text: page.category.label
                            elide: Text.ElideRight
                        }
                        PlasmaComponents.Button {
                            icon.source: page.monitor.updateIcon
                            icon.color: "white"
                            text: page.category.key === "flatpak" ? i18n("Aktualizuj Flatpak") : i18n("Aktualizuj źródło")
                            enabled: !page.monitor.updating && (!page.monitor.pacmanLock || page.category.key === "flatpak") && page.sourceData.state !== "disabled"
                            onClicked: page.chooseUpdate(page.category.key, "")
                        }
                    }
                    PlasmaComponents.Label {
                        Layout.fillWidth: true
                        text: page.category.key === "official" ? i18n("Oficjalne repozytoria aktualizują się razem.") : page.category.key === "aur" ? i18n("Najpierw pełny pacman, potem przegląd zmian AUR w terminalu.") : i18n("Wspólna lista instalacji systemowej i użytkownika.")
                        font: Kirigami.Theme.smallFont
                        wrapMode: Text.WordWrap
                    }
                    Repeater {
                        model: page.sourceData.errors || (page.sourceData.state === "error"
                            ? [i18n("Błąd źródła: %1", page.sourceData.message || "")] : [])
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
                                delegate: Rectangle {
                                    id: row
                                    required property int index
                                    required property var modelData
                                    readonly property string sourceKey: modelData.source || page.category.key
                                    width: scroll.availableWidth
                                    height: rowContent.implicitHeight + Kirigami.Units.smallSpacing * 2
                                    radius: Kirigami.Units.smallSpacing
                                    color: index % 2 ? "transparent" : page.monitor.tint(Kirigami.Theme.textColor, 0.045)

                                    RowLayout {
                                        id: rowContent
                                        anchors.fill: parent
                                        anchors.margins: Kirigami.Units.smallSpacing

                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 0
                                            PlasmaComponents.Label {
                                                Layout.fillWidth: true
                                                text: row.modelData.name
                                                textFormat: Text.PlainText
                                                elide: Text.ElideRight
                                            }
                                            PlasmaComponents.Label {
                                                Layout.fillWidth: true
                                                text: [row.modelData.scope, row.modelData.stale ? i18n("Niepotwierdzone") : "",
                                                       row.modelData.detail].filter(Boolean).join(" • ")
                                                textFormat: Text.PlainText
                                                font: Kirigami.Theme.smallFont
                                                opacity: 0.8
                                                elide: Text.ElideRight
                                            }
                                        }
                                        PlasmaComponents.ToolButton {
                                            visible: page.category.key !== "official"
                                            enabled: !page.monitor.updating && (!page.monitor.pacmanLock || page.category.key === "flatpak")
                                                && page.monitor.source(row.sourceKey).state === "ok" && !page.monitor.checkError
                                            icon.source: page.monitor.updateIcon
                                            icon.color: "white"
                                            text: row.modelData.scope
                                                ? i18n("Aktualizuj %1 (%2)", row.modelData.name, row.modelData.scope)
                                                : i18n("Aktualizuj %1", row.modelData.name)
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
                                    return i18n("Brak aktualizacji w tym źródle.");
                                case "disabled":
                                    return i18n("Brak menedżera tego źródła.");
                                case "error":
                                    return i18n("Lista pakietów jest niedostępna.");
                                default:
                                    return page.monitor.checking ? i18n("Sprawdzanie pakietów…") : i18n("Brak danych.");
                                }
                            }
                        }
                    }
                    PlasmaComponents.Label {
                        Layout.fillWidth: true
                        visible: !!page.sourceData.checked
                        text: page.sourceData.state === "error" || page.monitor.checkError ? i18n("Ostatni poprawny odczyt: %1", page.monitor.timeText(page.sourceData.checked)) : i18n("Sprawdzono: %1", page.monitor.timeText(page.sourceData.checked))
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
                text: page.pendingUpdate === "all" ? i18n("W panelu: pacman i Flatpak bez pytań o pakiety. Wszystko z przeglądem AUR otwórz w Konsole.") : i18n("W panelu: pełny pacman bez pytań o pakiety, po kopii Timeshift. Aby odpowiadać na pytania, użyj Konsole.")
            }
            RowLayout {
                Layout.alignment: Qt.AlignRight
                PlasmaComponents.Button {
                    text: i18n("Anuluj")
                    onClicked: page.pendingUpdate = ""
                }
                PlasmaComponents.Button {
                    text: page.pendingUpdate === "all" ? i18n("Wszystko z AUR w Konsole") : i18n("Konsole")
                    enabled: !page.monitor.updating && !page.monitor.pacmanLock
                    onClicked: {
                        const kind = page.pendingUpdate;
                        page.pendingUpdate = "";
                        page.monitor.runUpdate(kind, "");
                    }
                }
                PlasmaComponents.Button {
                    text: i18n("Uruchom w panelu")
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
                text: i18n("Aktualizuj wszystko")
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
                text: page.showOutput ? i18n("Pakiety") : i18n("Przebieg")
                onClicked: page.showOutput = !page.showOutput
            }
            PlasmaComponents.Button {
                icon.source: page.monitor.logIcon
                icon.color: "white"
                text: i18n("Dziennik")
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
                        text: i18n("Automatyczne aktualizacje systemu")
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
                            text: page.monitor.automatic ? i18n("Włączony") : i18n("Wyłączony")
                        }
                    }
                    PlasmaComponents.Button {
                        enabled: page.monitor.canToggle && !page.confirmAutomatic
                        text: page.monitor.automatic ? i18n("Wyłącz") : i18n("Włącz…")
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
                        text: !page.monitor.systemState.installed ? (page.monitor.automatic ? i18n("Aktywny jest stary automat. Wymagana migracja usługi.") : i18n("Automat wymaga zainstalowanej usługi systemowej.")) : page.confirmAutomatic ? i18n("Codziennie 13:00–13:45: pacman i Flatpak, bez AUR. Zaległy termin może ruszyć po włączeniu.") : page.monitor.automatic && page.monitor.systemState.next ? i18n("Następny termin: %1 • AUR zawsze ręcznie.", page.monitor.timeText(page.monitor.systemState.next)) : i18n("Harmonogram dotyczy pacmana i Flatpak. Wyłączenie nie blokuje aktualizacji ręcznych.")
                    }
                    PlasmaComponents.Button {
                        text: i18n("Kopie Timeshift")
                        enabled: !page.monitor.updating
                        onClicked: page.monitor.openTimeshift()
                        PlasmaComponents.ToolTip.text: i18n("Otwórz Timeshift. Liczbę kopii ustawisz w Ustawienia → Harmonogram.")
                        PlasmaComponents.ToolTip.visible: hovered
                    }
                }
                RowLayout {
                    Layout.alignment: Qt.AlignRight
                    visible: page.confirmAutomatic
                    PlasmaComponents.Button {
                        text: i18n("Anuluj")
                        onClicked: page.confirmAutomatic = false
                    }
                    PlasmaComponents.Button {
                        text: i18n("Potwierdź włączenie")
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

        WidgetReleaseRow {
            Layout.fillWidth: true
            monitor: page.monitor
        }

        SystemReleaseRow {
            Layout.fillWidth: true
            monitor: page.monitor
        }
    }
}
