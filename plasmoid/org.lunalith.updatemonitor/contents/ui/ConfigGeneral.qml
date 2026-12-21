import QtQuick
import QtQuick.Controls as QQC2
import org.kde.kirigami as Kirigami

Kirigami.FormLayout {
    id: page

    property alias cfg_refreshMinutes: refreshSpin.value
    property alias cfg_hideWhenZero: hideSwitch.checked
    property alias cfg_autoWidgetUpdates: widgetUpdates.checked

    QQC2.SpinBox {
        id: refreshSpin
        Kirigami.FormData.label: i18n("Interwał sprawdzania (minuty):")
        from: 5
        to: 1440
        stepSize: 5
    }

    QQC2.CheckBox {
        id: hideSwitch
        text: i18n("Przygasz ikonę, gdy brak aktualizacji")
    }

    QQC2.CheckBox {
        id: widgetUpdates
        text: i18n("Automatycznie aktualizuj sam widżet z GitHuba")
        Kirigami.FormData.label: i18n("Aktualizacje widżetu:")
    }
}
