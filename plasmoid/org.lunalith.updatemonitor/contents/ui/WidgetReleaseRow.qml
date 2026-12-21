import QtQuick
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.plasma.components as PlasmaComponents

RowLayout {
    id: row

    required property var monitor
    readonly property var release: monitor.widgetRelease
    readonly property bool restartNeeded: release.state === "installed"
    readonly property bool available: release.state === "available"
        || (release.state === "deferred" && !!release.version)

    PlasmaComponents.Label {
        Layout.fillWidth: true
        font: Kirigami.Theme.smallFont
        wrapMode: Text.Wrap
        maximumLineCount: 2
        elide: Text.ElideRight
        textFormat: Text.PlainText
        text: {
            if (row.monitor.widgetRestarting)
                return i18n("Uruchamianie Plasmy ponownie…");
            if (row.monitor.widgetBusy)
                return i18n("Sprawdzanie wydania widżetu…");
            if (row.monitor.widgetError)
                return row.monitor.widgetError;
            switch (row.release.state) {
            case "installed": return i18n("Widżet %1 zainstalowany. Zresetuj Plasmę, by wczytać nową wersję.", row.release.version);
            case "current": return i18n("Widżet %1 jest aktualny.", row.release.version);
            case "available": return i18n("Nowe wydanie widżetu: %1", row.release.version);
            case "deferred": return i18n("Aktualizację widżetu odłożono. Spróbuj po zakończeniu bieżącego przebiegu.");
            default: return row.monitor.autoWidgetUpdates
                ? i18n("Widżet • aktualizacje z GitHuba włączone")
                : i18n("Widżet • aktualizacje ręczne");
            }
        }
    }

    PlasmaComponents.Button {
        text: row.restartNeeded ? i18n("Zresetuj Plasmę")
            : row.available ? i18n("Zainstaluj widżet") : i18n("Sprawdź widżet")
        enabled: !row.monitor.widgetBusy && !row.monitor.updating && !row.monitor.widgetRestarting
        onClicked: {
            if (row.restartNeeded)
                row.monitor.restartPlasma();
            else
                row.monitor.checkWidget(row.available);
        }
    }
}
