pragma ComponentBehavior: Bound
import QtQuick
import org.kde.kirigami as Kirigami
import org.kde.plasma.plasmoid
import org.kde.plasma.plasma5support as Plasma5Support
import "TranslationCatalog.js" as TranslationCatalog

PlasmoidItem {
    id: root

    readonly property string widgetLanguage: Object.keys(TranslationCatalog.catalogs).includes(plasmoid.configuration.language)
        ? plasmoid.configuration.language : ""
    readonly property string helper: "/usr/bin/env ARCH_UPDATE_MONITOR_LANGUAGE=" + quote(widgetLanguage)
        + " /usr/bin/python3 " + quote(decodeURIComponent(
        Qt.resolvedUrl("../code/arch_update_check.py").toString().replace(/^file:\/\//, "")))
    readonly property string timerUnit: "arch-auto-update.timer"
    // Translate labels in the view so a language change does not recreate the tabs.
    readonly property var categories: [
        { key: "official", label: "Repositories" },
        { key: "aur", label: "AUR" },
        { key: "flatpak", label: "Flatpak" }
    ]
    readonly property var flatpakScopes: [
        { key: "flatpak_system", label: root.translate("System") },
        { key: "flatpak_user", label: root.translate("User") }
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
            errors: failed.map(scope => root.translate("%1: %2", scope.label, scope.data.message)),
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
    readonly property color accent: /^#[0-9a-f]{6}$/i.test(plasmoid.configuration.accentColor)
        ? plasmoid.configuration.accentColor : Kirigami.Theme.focusColor
    readonly property color accentText: luminance(accent) > 0.179 ? "black" : "white"

    property var sources: ({})
    property var systemState: ({})
    property bool checking: false
    property bool checked: false
    property bool recheck: false
    property bool toggling: false
    property bool panelPending: false
    property bool initialized: false
    property string checkError: ""
    property string statusError: ""
    property string actionError: ""
    property string detailsRequest: ""
    property string detailsText: ""
    property string detailsError: ""

    readonly property int refreshMinutes: Math.max(5, plasmoid.configuration["refreshMinutes"] || 60)
    readonly property bool dimWhenCurrent: plasmoid.configuration["hideWhenZero"] === true
    readonly property var panelRun: systemState.panel || ({})
    readonly property bool updating: panelPending || !!systemState.phase
    readonly property bool pacmanLock: systemState.pacman_lock === true
    readonly property bool reboot: !updating && systemState.reboot === true
    readonly property bool automatic: systemState.automatic === true
    readonly property bool canToggle: systemState.installed === true && !statusError && !toggling
    readonly property var last: systemState.last || ({})
    readonly property int totalCount: categories.reduce((sum, item) => sum + items(item.key).length, 0)
    readonly property bool hasAvailableUpdates: !checkError
        && sourceKeys.some(key => sources[key]?.state === "ok" && sources[key].items.length > 0)
    readonly property bool incomplete: !!checkError || sourceKeys.some(key => sources[key]?.state === "error")
    readonly property bool attention: incomplete || !!statusError || !!actionError || reboot || pacmanLock
                                     || last.state === "failed" || last.state === "warning"
    readonly property string phaseText: {
        switch (systemState.phase) {
        case "starting": return root.translate("Starting scheduled update")
        case "waiting": return root.translate("Waiting for the pacman database")
        case "snapshot": return root.translate("Creating a Timeshift snapshot")
        case "official": return root.translate("Updating official repositories")
        case "flatpak": return root.translate("Updating Flatpak")
        case "report": return root.translate("Saving the summary")
        case "panel": return root.translate("Manual update in the widget")
        case "manual": return root.translate("Manual update in the terminal")
        case "transaction": return root.translate("Pacman is running outside the widget")
        case "build": return root.translate("Building packages")
        default: return panelPending ? root.translate("Starting update…") : ""
        }
    }

    toolTipMainText: updating ? phaseText
        : pacmanLock ? root.translate("Pacman database is locked (db.lck)")
        : checking ? root.translate("Checking for updates…")
        : incomplete ? root.translate("Could not check all sources")
        : !checked ? root.translate("System Updates")
        : totalCount > 0 ? root.translate("Available updates: %1", totalCount)
        : root.translate("No updates found")
    toolTipSubText: pacmanLock ? root.translate("Pacman is not running. Check whether an update was interrupted.")
        : reboot ? root.translate("The kernel has changed. Check the update result before restarting.")
        : automatic ? root.translate("Scheduled updates enabled: pacman and Flatpak") : root.translate("Scheduled updates disabled. Manual updates are available.")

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

    function translate(message, ...args) {
        if (!widgetLanguage)
            return i18n(message, ...args);
        const template = TranslationCatalog.catalogs[widgetLanguage][message] || message;
        return template.replace(/%([1-9][0-9]*)/g, (match, index) => args[Number(index) - 1] ?? match);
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
            throw new Error((data["stderr"] || "").trim() || root.translate("Exit code: %1", data["exit code"]));
        return JSON.parse(data["stdout"] || "");
    }

    function requestDetails(kind, target) {
        clearDetails();
        detailsRequest = helper + " --details " + quote(kind) + " " + quote(target);
        detailsSource.connectSource(detailsRequest);
    }

    function clearDetails() {
        if (detailsRequest)
            detailsSource.disconnectSource(detailsRequest);
        detailsRequest = "";
        detailsText = "";
        detailsError = "";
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

    Plasma5Support.DataSource {
        id: detailsSource
        engine: "executable"
        onNewData: (name, data) => {
            disconnectSource(name);
            if (root.detailsRequest !== name)
                return;
            root.detailsRequest = "";
            try {
                root.detailsText = root.payload(data).text;
            } catch (error) {
                root.detailsError = error.message;
            }
        }
    }

    Plasma5Support.DataSource {
        id: statusSource
        engine: "executable"
        onNewData: (name, data) => {
            disconnectSource(name);
            if (name !== root.helper + " --status")
                return;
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
            if (name !== root.helper + " --check") {
                root.checking = false;
                root.recheck = false;
                root.refresh();
                return;
            }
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
                    const detail = (data["stderr"] || "").trim() || root.translate("Make sure Timeshift is installed and that you approved the authorization request.");
                    root.actionError = root.translate("Could not open Timeshift: %1", detail);
                }
                return;
            }
            if (panel)
                root.panelPending = false;
            if (policy)
                root.toggling = false;
            if (data["exit code"] !== 0 && (!panel || (data["stderr"] || "").trim())) {
                root.actionError = policy && (data["exit code"] === 126 || data["exit code"] === 127)
                    ? root.translate("The operation was not authorized or access was denied.")
                    : (data["stderr"] || "").trim() || root.translate("The command failed (exit code %1).", data["exit code"]);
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
    onExpandedChanged: if (expanded) refreshStatus()
    onWidgetLanguageChanged: {
        if (!initialized)
            return;
        actionError = "";
        refreshStatus();
        if (incomplete)
            refresh();
    }
    Component.onCompleted: {
        initialized = true;
        refreshStatus();
    }
}
