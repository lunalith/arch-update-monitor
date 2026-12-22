pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import org.kde.plasma.components as PlasmaComponents

RowLayout {
    id: row

    required property var monitor
    readonly property bool bootstrapNeeded: monitor.systemState.installed === true
        && !!monitor.systemUpdateVersion && !monitor.systemVersion
    visible: bootstrapNeeded || monitor.systemUpdateAvailable || monitor.systemUpdateBusy
        || !!monitor.systemUpdateError || !!monitor.systemUpdateApplied

    PlasmaComponents.Label {
        Layout.fillWidth: true
        font: Kirigami.Theme.smallFont
        wrapMode: Text.Wrap
        textFormat: Text.PlainText
        color: row.monitor.systemUpdateError ? Kirigami.Theme.negativeTextColor : Kirigami.Theme.textColor
        text: {
            if (row.monitor.systemUpdateBusy)
                return i18n("Aktualizacja usług… Potwierdź dostęp administratora w oknie KDE.")
            if (row.monitor.systemUpdateError)
                return row.monitor.systemUpdateError;
            if (row.bootstrapNeeded)
                return i18n("Aby włączyć podpisane aktualizacje usług, uruchom raz instalator części systemowej.")
            if (row.monitor.systemUpdateAvailable)
                return i18n("Podpisany pakiet usług: %1", row.monitor.systemUpdateVersion);
            return i18n("Usługi zaktualizowano do %1.", row.monitor.systemUpdateApplied);
        }
    }

    PlasmaComponents.Button {
        visible: row.monitor.systemUpdateAvailable
        enabled: !row.monitor.updating && !row.monitor.widgetBusy && !row.monitor.widgetRestarting && !row.monitor.toggling
        text: i18n("Aktualizuj usługi")
        onClicked: row.monitor.updateSystem()
    }
}
