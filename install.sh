#!/usr/bin/bash
set -euo pipefail
export PATH=/usr/bin

die() { printf '%s\n' "$1" >&2; exit 1; }

(( EUID != 0 )) || die "Widżet instaluj jako użytkownik sesji KDE, bez sudo."
(( $# <= 1 )) || die "Podaj najwyżej jedną opcję. Zobacz --help."
action=${1:---widget}
case "$action" in
    --help|-h)
        printf '%s\n' 'Użycie: bash install.sh [--widget | --new-widget]' \
            'Instaluje wyłącznie widżet. Nie instaluje ani nie aktualizuje usług systemowych.'
        exit
        ;;
    --widget|--new-widget) ;;
    --with-system|--system|--uninstall)
        die "Operacje na usługach systemowych zostały wycofane z instalatora ZIP."
        ;;
    *) die "Nieznana opcja: $action. Zobacz --help." ;;
esac

grep -Fxq 'ID=arch' /etc/os-release || die "Ta paczka wymaga Arch Linux z KDE Plasma 6."
for tool in kpackagetool6 python3 checkupdates konsole flock; do
    command -v "$tool" >/dev/null || die "Brakuje polecenia $tool. Zobacz wymagania w README.md."
done

src=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
widget=org.lunalith.updatemonitor
legacy=org.patryk.updatemonitor
if [[ -n ${XDG_RUNTIME_DIR:-} ]]; then
    exec 8>>"$XDG_RUNTIME_DIR/arch-update-widget.lock"
    flock -n 8 || die "Inna instalacja widżetu już trwa."
fi
if [[ $action != --new-widget ]] &&
    ! kpackagetool6 -t Plasma/Applet -s "$widget" >/dev/null 2>&1 &&
    kpackagetool6 -t Plasma/Applet -s "$legacy" >/dev/null 2>&1; then
    widget=$legacy
fi
package="$src/plasmoid/$widget"
[[ -f $package/metadata.json ]] || die "Aby zachować stary identyfikator, użyj instalatora z ZIP-a."
installed="${XDG_DATA_HOME:-$HOME/.local/share}/plasma/plasmoids/$widget"
if kpackagetool6 -t Plasma/Applet -s "$widget" >/dev/null 2>&1; then
    if cmp -s "$package/metadata.json" "$installed/metadata.json"; then
        printf '%s\n' "Ta wersja widżetu jest już zainstalowana."
    else
        kpackagetool6 -t Plasma/Applet -u "$package"
    fi
else
    kpackagetool6 -t Plasma/Applet -i "$package"
fi

printf '%s\n' 'Dodaj „Aktualizacje systemu” z listy widżetów KDE.' \
    'Jeśli widżet był już na panelu, wczytaj nową wersję: systemctl --user restart plasma-plasmashell.service'
