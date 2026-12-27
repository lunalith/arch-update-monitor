import QtQuick
import QtQuick.Controls as QQC2
import QtQuick.Dialogs
import QtQuick.Layouts
import org.kde.kirigami as Kirigami
import "TranslationCatalog.js" as TranslationCatalog

Kirigami.FormLayout {
    id: page

    property alias cfg_refreshMinutes: refreshSpin.value
    property alias cfg_hideWhenZero: hideSwitch.checked
    property string cfg_language: ""
    property string cfg_accentColor: ""
    readonly property color accent: /^#[0-9a-f]{6}$/i.test(cfg_accentColor)
        ? cfg_accentColor : Kirigami.Theme.focusColor
    readonly property var languages: [{ code: "", name: i18n("Follow Plasma") }].concat(
        Object.keys(TranslationCatalog.catalogs).map(code => ({
            code: code,
            name: Qt.locale(code).nativeLanguageName || code
        })))

    QQC2.SpinBox {
        id: refreshSpin
        Kirigami.FormData.label: i18n("Check interval (minutes):")
        from: 5
        to: 1440
        stepSize: 5
    }

    QQC2.CheckBox {
        id: hideSwitch
        text: i18n("Dim the icon when there are no updates")
    }

    QQC2.ComboBox {
        Kirigami.FormData.label: i18n("Widget language:")
        textRole: "name"
        valueRole: "code"
        model: page.languages
        currentIndex: Math.max(0, page.languages.findIndex(language => language.code === page.cfg_language))
        onActivated: index => page.cfg_language = valueAt(index)
    }

    RowLayout {
        Kirigami.FormData.label: i18n("Accent color:")

        Rectangle {
            Layout.preferredWidth: Kirigami.Units.iconSizes.small
            Layout.preferredHeight: width
            radius: Kirigami.Units.smallSpacing
            color: page.accent
            border.color: Kirigami.Theme.textColor
            border.width: 1
        }

        QQC2.Button {
            text: i18n("Choose color…")
            onClicked: {
                accentDialog.selectedColor = page.accent;
                accentDialog.open();
            }
        }

        QQC2.Button {
            text: i18n("Use Plasma color")
            enabled: page.cfg_accentColor !== ""
            onClicked: page.cfg_accentColor = ""
        }
    }

    ColorDialog {
        id: accentDialog
        title: i18n("Accent color")
        onAccepted: page.cfg_accentColor = selectedColor.toString()
    }
}
