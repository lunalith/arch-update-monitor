pragma ComponentBehavior: Bound
import QtQuick
import org.kde.kirigami as Kirigami
import org.kde.plasma.plasmoid
import org.kde.plasma.plasma5support as Plasma5Support

PlasmoidItem {
    id: root

    readonly property string helper: "/usr/bin/python3 " + quote(decodeURIComponent(
        Qt.resolvedUrl("../code/arch_update_check.py").toString().replace(/^file:\/\//, "")))
    readonly property string widgetHelper: "/usr/bin/python3 -B " + quote(decodeURIComponent(
        Qt.resolvedUrl("../code/widget_update.py").toString().replace(/^file:\/\//, "")))
    readonly property string timerUnit: "arch-auto-update.timer"
    readonly property var categories: [
        { key: "official", label: i18n("Repozytoria") },
        { key: "aur", label: i18n("AUR") },
        { key: "flatpak", label: i18n("Flatpak") }
    ]
    readonly property var flatpakScopes: [
        { key: "flatpak_system", label: i18n("System") },
        { key: "flatpak_user", label: i18n("Użytkownik") }
    ]
    readonly property var sourceKeys: ["official", "aur"].concat(flatpakScopes.map(scope => scope.key))
    readonly property var flatpakSource: {
        const relevant = flatpakScopes.map(scope => ({
            key: scope.key,
            label: scope.label,
            data: sources[scope.key] || {}
        })).filter(scope => scope.data.state !== "disabled");
        const failed = relevant.filter(scope => scope.data.state === "error");
        return {
            state: !relevant.length ? "disabled" : failed.length ? "error"
                : relevant.every(scope => scope.data.state === "ok") ? "ok" : "",
            errors: failed.map(scope => i18n("%1: %2", scope.label, scope.data.message)),
            checked: relevant.length ? Math.min(...relevant.map(scope => scope.data.checked || 0)) : 0,
            items: relevant.reduce((rows, scope) => rows.concat((scope.data.items || []).map(item => Object.assign({}, item, {
                source: scope.key,
                scope: scope.label,
                stale: scope.data.state === "error"
            }))), [])
        };
    }
    readonly property url updateIcon: Qt.resolvedUrl("../images/update.svg")
    readonly property url refreshIcon: Qt.resolvedUrl("../images/refresh.svg")
    readonly property url warningIcon: Qt.resolvedUrl("../images/warning.svg")
    readonly property url logIcon: Qt.resolvedUrl("../images/log.svg")
    readonly property url statusIcon: updating || checking ? refreshIcon : attention ? warningIcon : updateIcon
    readonly property color accent: Kirigami.Theme.focusColor
    readonly property color accentText: luminance(accent) > 0.179 ? "black" : "white"

    property var sources: ({})
    property var systemState: ({})
    property bool checking: false
    property bool checked: false
    property bool recheck: false
    property bool toggling: false
    property bool panelPending: false
    property string checkError: ""
    property string statusError: ""
    property string actionError: ""
    property bool widgetBusy: false
    property bool widgetRestarting: false
    property var widgetRelease: ({})
    property string widgetError: ""
    property bool systemUpdateBusy: false
    property string systemUpdateError: ""
    property string systemUpdateApplied: ""

    readonly property int refreshMinutes: Math.max(5, plasmoid.configuration["refreshMinutes"] || 60)
    readonly property bool dimWhenCurrent: plasmoid.configuration["hideWhenZero"] === true
    readonly property bool autoWidgetUpdates: plasmoid.configuration["autoWidgetUpdates"] === true
    readonly property var panelRun: systemState.panel || ({})
    readonly property bool updating: panelPending || systemUpdateBusy || !!systemState.phase
    readonly property bool pacmanLock: systemState.pacman_lock === true
    readonly property bool reboot: !updating && systemState.reboot === true
    readonly property bool automatic: systemState.automatic === true
    readonly property bool canToggle: systemState.installed === true && !statusError && !toggling
    readonly property string systemVersion: systemUpdateApplied || systemState.system_version || ""
    readonly property string systemUpdateVersion: widgetRelease.systemVersion || ""
    readonly property bool systemUpdateAvailable: !!systemVersion && !!systemUpdateVersion
        && versionNewer(systemUpdateVersion, systemVersion)
    readonly property var last: systemState.last || ({})
    readonly property int totalCount: categories.reduce((sum, item) => sum + items(item.key).length, 0)
    readonly property bool hasAvailableUpdates: !checkError
        && sourceKeys.some(key => sources[key]?.state === "ok" && sources[key].items.length > 0)
    readonly property bool incomplete: !!checkError || sourceKeys.some(key => sources[key]?.state === "error")
    readonly property bool attention: incomplete || !!statusError || !!actionError || reboot || pacmanLock
                                     || last.state === "failed" || last.state === "warning"
    readonly property string phaseText: {
        switch (systemState.phase) {
        case "starting": return i18n("Uruchamianie automatu")
        case "waiting": return i18n("Oczekiwanie na bazę pacmana")
        case "snapshot": return i18n("Tworzenie kopii Timeshift")
        case "official": return i18n("Aktualizowanie oficjalnych repozytoriów")
        case "flatpak": return i18n("Aktualizowanie Flatpak")
        case "report": return i18n("Zapisywanie podsumowania")
        case "panel": return i18n("Ręczna aktualizacja z panelu")
        case "manual": return i18n("Ręczna aktualizacja w terminalu")
        case "transaction": return i18n("Pacman działa poza widżetem")
        case "build": return i18n("Budowanie pakietów")
        default: return panelPending ? i18n("Uruchamianie aktualizacji…") : ""
        }
    }

    toolTipMainText: updating ? phaseText
        : pacmanLock ? i18n("Blokada bazy pacmana (db.lck)")
        : checking ? i18n("Sprawdzanie aktualizacji…")
        : incomplete ? i18n("Nie udało się sprawdzić wszystkich źródeł")
        : !checked ? i18n("Aktualizacje systemu")
        : totalCount > 0 ? i18n("Dostępne aktualizacje: %1", totalCount)
        : i18n("Nie znaleziono aktualizacji")
    toolTipSubText: pacmanLock ? i18n("Nie wykryto pacmana. Sprawdź, czy aktualizacja nie została przerwana.")
        : reboot ? i18n("Zmieniono jądro. Przed restartem sprawdź wynik aktualizacji.")
        : automatic ? i18n("Harmonogram włączony: pacman i Flatpak") : i18n("Harmonogram wyłączony. Aktualizacje ręczne są dostępne.")

    compactRepresentation: CompactRepresentation { monitor: root }
    fullRepresentation: FullRepresentation { monitor: root }

    function tint(color, opacity) {
        return Qt.rgba(color.r, color.g, color.b, opacity);
    }

    function luminance(color) {
        const linear = channel => channel <= 0.04045 ? channel / 12.92 : Math.pow((channel + 0.055) / 1.055, 2.4);
        return 0.2126 * linear(color.r) + 0.7152 * linear(color.g) + 0.0722 * linear(color.b);
    }

    function quote(value) {
        return "'" + value.replace(/'/g, "'\\''") + "'";
    }

    function source(key) {
        return key === "flatpak" ? flatpakSource : (sources[key] || {});
    }

    function items(key) {
        return source(key).items || [];
    }

    function timeText(epoch) {
        return epoch ? Qt.formatDateTime(new Date(epoch * 1000), "dd.MM.yyyy HH:mm") : "";
    }

    function refresh() {
        if (checking || updating)
            return;
        checking = true;
        checkSource.connectSource(helper + " --check");
    }

    function refreshStatus() {
        statusSource.connectSource(helper + " --status");
    }

    function payload(data) {
        if (data["exit code"] !== 0)
            throw new Error((data["stderr"] || "").trim() || i18n("Kod wyjścia: %1", data["exit code"]));
        return JSON.parse(data["stdout"] || "");
    }

    function runUpdate(kind, target) {
        actionError = "";
        actions.connectSource("/usr/bin/konsole --separate --hold -e " + helper
            + " --update " + quote(kind) + (target ? " " + quote(target) : ""));
    }

    function runPanelUpdate(kind, target) {
        actionError = "";
        panelPending = true;
        actions.connectSource(helper + " --panel-update " + quote(kind) + (target ? " " + quote(target) : ""));
        refreshStatus();
    }

    function showLog() {
        actionError = "";
        actions.connectSource("/usr/bin/konsole --separate --hold -e " + helper + " --journal");
    }

    function openTimeshift() {
        actionError = "";
        actions.connectSource("/usr/bin/timeshift-launcher");
    }

    function setAutomatic(enabled) {
        if (!canToggle)
            return;
        actionError = "";
        toggling = true;
        actions.connectSource("/usr/bin/pkexec /usr/bin/systemctl "
            + (enabled ? "enable" : "disable") + " --now " + timerUnit);
    }

    function versionNewer(candidate, current) {
        const left = candidate.split(".").map(Number);
        const right = current.split(".").map(Number);
        for (let i = 0; i < 3; i++) {
            const a = left[i] || 0;
            const b = right[i] || 0;
            if (a !== b)
                return a > b;
        }
        return false;
    }

    function updateSystem() {
        if (!systemUpdateAvailable || updating || widgetBusy || widgetRestarting || toggling)
            return;
        systemUpdateError = "";
        systemUpdateBusy = true;
        systemUpdateSource.connectSource(widgetHelper + " --apply-system " + quote(systemUpdateVersion));
    }

    function checkWidget(apply) {
        if (widgetBusy || widgetRelease.state === "installed")
            return;
        if (updating && apply) {
            widgetRelease = { state: "deferred", version: widgetRelease.version };
            return;
        }
        widgetBusy = true;
        widgetError = "";
        widgetSource.connectSource(widgetHelper + (apply ? " --apply" : ""));
    }

    function restartPlasma() {
        if (widgetRelease.state !== "installed" || widgetBusy || widgetRestarting || updating)
            return;
        widgetError = "";
        widgetRestarting = true;
        restartSource.connectSource("/usr/bin/systemctl --user --no-block restart plasma-plasmashell.service");
    }

    Plasma5Support.DataSource {
        id: systemUpdateSource
        engine: "executable"
        onNewData: (name, data) => {
            disconnectSource(name);
            root.systemUpdateBusy = false;
            try {
                root.systemUpdateApplied = root.payload(data).version;
            } catch (error) {
                root.systemUpdateError = error.message;
            }
            root.refreshStatus();
        }
    }

    Plasma5Support.DataSource {
        id: restartSource
        engine: "executable"
        onNewData: (name, data) => {
            disconnectSource(name);
            if (data["exit code"] !== 0) {
                root.widgetRestarting = false;
                const detail = (data["stderr"] || "").trim() || i18n("Kod wyjścia: %1", data["exit code"]);
                root.widgetError = i18n("Nie udało się uruchomić ponownie Plasmy: %1", detail);
            }
        }
    }

    Plasma5Support.DataSource {
        id: widgetSource
        engine: "executable"
        onNewData: (name, data) => {
            disconnectSource(name);
            root.widgetBusy = false;
            try {
                root.widgetRelease = root.payload(data);
                if (root.autoWidgetUpdates && root.widgetRelease.state === "available")
                    root.checkWidget(true);
            } catch (error) {
                root.widgetError = error.message;
            }
        }
    }

    Plasma5Support.DataSource {
        id: statusSource
        engine: "executable"
        onNewData: (name, data) => {
            disconnectSource(name);
            const wasUpdating = root.updating;
            const previousFinish = root.last.finished || 0;
            try {
                const state = root.payload(data);
                root.systemState = state;
                root.statusError = state.errors.join("\n");
            } catch (error) {
                root.statusError = error.message;
            }
            if (!root.updating && (wasUpdating || (root.last.finished || 0) > previousFinish) && root.checking)
                root.recheck = true;
            else if (!root.updating && (!root.checked || wasUpdating || (root.last.finished || 0) > previousFinish))
                root.refresh();
        }
    }

    Plasma5Support.DataSource {
        id: checkSource
        engine: "executable"
        onNewData: (name, data) => {
            disconnectSource(name);
            try {
                const incoming = root.payload(data).sources;
                const next = {};
                for (const key of root.sourceKeys) {
                    const entry = incoming[key];
                    if (entry.state === "error") {
                        entry.items = root.items(key);
                        entry.checked = root.sources[key]?.checked || 0;
                    }
                    next[key] = entry;
                }
                root.sources = next;
                root.checkError = "";
            } catch (error) {
                root.checkError = error.message;
            }
            root.checked = true;
            root.checking = false;
            if (root.recheck) {
                root.recheck = false;
                root.refresh();
            }
        }
    }

    Plasma5Support.DataSource {
        id: actions
        engine: "executable"
        onNewData: (name, data) => {
            disconnectSource(name);
            const policy = name.startsWith("/usr/bin/pkexec ");
            const panel = name.includes(" --panel-update ");
            if (name === "/usr/bin/timeshift-launcher") {
                if (data["exit code"] !== 0) {
                    const detail = (data["stderr"] || "").trim() || i18n("Sprawdź, czy Timeshift jest zainstalowany i potwierdzono autoryzację.");
                    root.actionError = i18n("Nie udało się otworzyć Timeshift: %1", detail);
                }
                return;
            }
            if (panel)
                root.panelPending = false;
            if (policy)
                root.toggling = false;
            if (data["exit code"] !== 0 && (!panel || (data["stderr"] || "").trim())) {
                root.actionError = policy && (data["exit code"] === 126 || data["exit code"] === 127)
                    ? i18n("Nie potwierdzono operacji lub odmówiono dostępu.")
                    : (data["stderr"] || "").trim() || i18n("Polecenie nie powiodło się (kod %1).", data["exit code"]);
            }
            root.refreshStatus();
            if (!policy)
                root.refresh();
        }
    }

    Timer {
        interval: root.panelPending || root.panelRun.state === "running" ? 1000
                  : root.expanded || root.updating ? 4000 : 15000
        running: true
        repeat: true
        onTriggered: root.refreshStatus()
    }
    Timer {
        interval: root.refreshMinutes * 60000
        running: true
        repeat: true
        onTriggered: root.refresh()
    }
    Timer {
        interval: 8000
        running: root.autoWidgetUpdates
        onTriggered: root.checkWidget(false)
    }
    Timer {
        interval: 12 * 60 * 60 * 1000
        running: root.autoWidgetUpdates
        repeat: true
        onTriggered: root.checkWidget(false)
    }
    Timer {
        interval: 15 * 60 * 1000
        running: root.autoWidgetUpdates && root.widgetRelease.state === "deferred"
        repeat: true
        onTriggered: root.checkWidget(false)
    }
    onExpandedChanged: if (expanded) refreshStatus()
    Component.onCompleted: refreshStatus()
}
