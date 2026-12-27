#!/usr/bin/bash
set -euo pipefail
export PATH=/usr/bin

die() { printf '%s\n' "$1" >&2; exit 1; }

(( EUID != 0 )) || die "Install the widget from your Plasma account, without sudo."
(( $# <= 1 )) || die "Pass at most one option. See --help."
action=${1:---widget}
case "$action" in
    --help|-h)
        printf '%s\n' 'Usage: bash install.sh [--widget | --new-widget]' \
            'Installs only the widget. It does not install or update system services.'
        exit
        ;;
    --widget|--new-widget) ;;
    --with-system|--system|--uninstall)
        die "The ZIP installer no longer manages system services."
        ;;
    *) die "Unknown option: $action. See --help." ;;
esac

grep -Fxq 'ID=arch' /etc/os-release || die "This package requires Arch Linux with KDE Plasma 6."
for tool in kpackagetool6 python3 checkupdates konsole flock; do
    command -v "$tool" >/dev/null || die "Missing command: $tool. See the requirements in README.md."
done

src=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
widget=org.lunalith.updatemonitor
legacy=org.patryk.updatemonitor
if [[ -n ${XDG_RUNTIME_DIR:-} ]]; then
    exec 8>>"$XDG_RUNTIME_DIR/arch-update-widget.lock"
    flock -n 8 || die "Another widget installation is already running."
fi
if [[ $action != --new-widget ]] &&
    ! kpackagetool6 -t Plasma/Applet -s "$widget" >/dev/null 2>&1 &&
    kpackagetool6 -t Plasma/Applet -s "$legacy" >/dev/null 2>&1; then
    widget=$legacy
fi
package="$src/plasmoid/$widget"
[[ -f $package/metadata.json ]] || die "Use the ZIP installer to keep the legacy widget ID."
if [[ ! -f $package/contents/ui/TranslationCatalog.js ]]; then
    [[ -f $src/build_zip.py ]] || die "The widget archive is incomplete. Download it again."
    command -v msgfmt >/dev/null || die "Install GNU gettext to install from a source checkout."
    staging=$(mktemp -d)
    trap 'find "$staging" -depth -delete' EXIT
    cp -a -- "$package" "$staging/$widget"
    package="$staging/$widget"
    python3 "$src/build_zip.py" --compile-locales "$package/contents"
fi
installed="${XDG_DATA_HOME:-$HOME/.local/share}/plasma/plasmoids/$widget"
if [[ -f $installed/metadata.json ]]; then
    if cmp -s "$package/metadata.json" "$installed/metadata.json"; then
        printf '%s\n' "This widget version is already installed."
    else
        kpackagetool6 -t Plasma/Applet -u "$package"
    fi
else
    kpackagetool6 -t Plasma/Applet -i "$package"
fi

printf '%s\n' 'Add System Updates (Aktualizacje systemu in Polish) from the widget picker.' \
    'If the widget is already on your panel, reload it: systemctl --user restart plasma-plasmashell.service'
