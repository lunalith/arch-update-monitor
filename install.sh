#!/usr/bin/bash
set -euo pipefail
export PATH=/usr/bin

src=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
widget=org.lunalith.updatemonitor
legacy_widget=org.patryk.updatemonitor
package="$src/plasmoid/$widget"
service=arch-auto-update.service
panel_service=arch-update-panel.service
timer=arch-auto-update.timer
unit_dir=/etc/systemd/system
config=/etc/arch-auto-update.conf
panel_log=/var/lib/arch-auto-update/panel-pacman.log
system_updater_dir=/usr/local/lib/arch-update-monitor
system_version=/var/lib/arch-auto-update/system-version
action=${1:---widget}

bold= cyan= green= yellow= red= reset=
if [[ -t 1 && -n ${TERM:-} && $TERM != dumb && ! -v NO_COLOR ]]; then
    bold=$'\e[1m' cyan=$'\e[36m' green=$'\e[32m' yellow=$'\e[33m' red=$'\e[31m' reset=$'\e[0m'
fi

heading() { printf '\n%s%sLunalith | Aktualizacje systemu%s\n  %s\n' "$bold" "$cyan" "$reset" "$1"; }
step() { printf '\n%s[%s]%s %s\n' "$cyan" "$1" "$reset" "$2"; }
ok() { printf '  %s[OK]%s %s\n' "$green" "$reset" "$1"; }
warn() { printf '  %s[UWAGA]%s %s\n' "$yellow" "$reset" "$1" >&2; }
error() { printf '  %s[BŁĄD]%s %s\n' "$red" "$reset" "$1" >&2; }
die() { error "$1"; exit "${2:-1}"; }

usage() {
    printf '%s\n' \
        'Użycie: bash install.sh [tryb]' \
        '  --widget       Tylko widżet, bez sudo (domyślnie)' \
        '  --with-system  Widżet i usługi systemowe (sudo, Timeshift, jq)' \
        '  --new-widget   Instaluj Lunalith obok starszego widżetu' \
        '  --system       Tylko usługi systemowe (uruchom przez sudo)' \
        '  --uninstall    Usuń usługi systemowe, zachowaj widżet (sudo)' \
        '  --help         Pokaż dostępne tryby'
}

(( $# <= 1 )) || die "Podaj jeden tryb. Dostępne opcje: bash install.sh --help." 2
case "$action" in
    --help|-h) heading "Opcje instalatora"; printf '\n'; usage; exit ;;
    --widget|--with-system|--new-widget|--system|--uninstall) ;;
    *) die "Nieznany tryb: $action. Dostępne opcje: bash install.sh --help." 2 ;;
esac

need() {
    local name package_name
    local -a missing=()
    for name; do
        if ! command -v "$name" >/dev/null; then
            case "$name" in
                kpackagetool6) package_name=kpackage ;;
                python3) package_name=python ;;
                checkupdates|pacdiff) package_name=pacman-contrib ;;
                flock) package_name=util-linux ;;
                systemctl|systemd-analyze) package_name=systemd ;;
                gpgv) package_name=gnupg ;;
                *) package_name=$name ;;
            esac
            missing+=("$name (pakiet: $package_name)")
        fi
    done
    if (( ${#missing[@]} )); then
        error "Brakuje wymaganych narzędzi:"
        printf '    - %s\n' "${missing[@]}" >&2
        die "Zainstaluj wskazane pakiety i uruchom instalator ponownie. Szczegóły: README.md."
    fi
}

if [[ $action != --uninstall ]] && ! grep -Fxq 'ID=arch' /etc/os-release; then
    die "Ta paczka jest przeznaczona dla Arch Linux z KDE Plasma 6."
fi

case "$action" in
    --widget|--with-system|--new-widget)
        heading "Instalacja widżetu Plasma 6"
        step 1 "Sprawdzanie wymagań"
        (( EUID != 0 )) || die "Widżet instaluj jako użytkownik sesji KDE, bez sudo."
        need kpackagetool6 python3 checkupdates konsole flock
        if [[ $action == --with-system ]]; then
            need sudo
        fi
        ok "Narzędzia widżetu są dostępne."

        step 2 "Instalacja w katalogu użytkownika"
        (
            if [[ -n ${XDG_RUNTIME_DIR:-} ]]; then
                exec 8>>"$XDG_RUNTIME_DIR/arch-update-widget.lock"
                flock -n 8 || die "Inna instalacja widżetu już trwa."
            fi
            if [[ $action != --new-widget ]] &&
                ! kpackagetool6 -t Plasma/Applet -s "$widget" >/dev/null 2>&1 &&
                kpackagetool6 -t Plasma/Applet -s "$legacy_widget" >/dev/null 2>&1; then
                widget=$legacy_widget
                package="$src/plasmoid/$widget"
                if [[ ! -f $package/metadata.json ]]; then
                    die "Aby zachować stary identyfikator, użyj instalatora z ZIP-a pobranego z GitHub Releases."
                fi
            fi
            installed="${XDG_DATA_HOME:-$HOME/.local/share}/plasma/plasmoids/$widget"
            if kpackagetool6 -t Plasma/Applet -s "$widget" >/dev/null 2>&1; then
                if cmp -s "$package/metadata.json" "$installed/metadata.json"; then
                    ok "Ta wersja widżetu jest już zainstalowana."
                else
                    kpackagetool6 -t Plasma/Applet -u "$package" || die "Nie udało się zaktualizować widżetu. Zobacz komunikat KPackage powyżej."
                fi
            else
                kpackagetool6 -t Plasma/Applet -i "$package" || die "Nie udało się zainstalować widżetu. Zobacz komunikat KPackage powyżej."
            fi
        )
        ok "Widżet jest zainstalowany."
        if [[ $action == --with-system ]]; then
            step 3 "Uruchomienie instalatora usług z sudo"
            sudo -- /usr/bin/bash "$src/install.sh" --system ||
                die "Część systemowa nie została ukończona. Widżet pozostał zainstalowany."
        else
            printf '  Usługi systemowe nie zostały zmienione. Tryb z usługami: bash install.sh --with-system\n'
        fi
        printf '\n%sGotowe.%s Dodaj „Aktualizacje systemu” z listy widżetów KDE.\n' "$bold" "$reset"
        printf '  Jeśli widżet był już na panelu, wczytaj nową wersję poleceniem:\n'
        printf '    systemctl --user restart plasma-plasmashell.service\n'
        exit
        ;;
esac
(( EUID == 0 )) || die "Operacja systemowa wymaga sudo lub pkexec."

if [[ $action == --system ]]; then
    heading "Instalacja usług systemowych"
    step 1 "Sprawdzanie wymagań (w tym Timeshift i jq)"
    need systemctl systemd-analyze timeshift pacman pacdiff python3 gpgv flock
    version=$(python3 -I -c 'import json, re, sys; from pathlib import Path
version = json.loads(Path(sys.argv[1]).read_text(encoding="utf-8"))["KPlugin"]["Version"]
if not re.fullmatch(r"[0-9]{1,6}(?:\.[0-9]{1,6}){1,2}", version):
    sys.exit("Nieprawidłowa wersja pakietu usług.")
print(version)' "$package/metadata.json")
    target_uid=${SUDO_UID:-${PKEXEC_UID:-}}
    if [[ ! $target_uid =~ ^[1-9][0-9]*$ ]] || ! getent passwd "$target_uid" >/dev/null; then
        die "Uruchom sudo bash install.sh --system z konta użytkownika Plasma."
    fi
    if [[ -e /etc/sudoers.d/99-pacman-paru || -L /etc/sudoers.d/99-pacman-paru ]]; then
        die "Wykryto dawną regułę /etc/sudoers.d/99-pacman-paru. Sprawdź ją przez visudo przed instalacją; nie zmieniono konfiguracji."
    fi
else
    heading "Usuwanie usług systemowych"
    need systemctl flock
fi

ensure_idle() {
    local unit state
    for unit in "$service" "$panel_service"; do
        state=$(systemctl show -p ActiveState --value "$unit") ||
            die "Nie udało się sprawdzić stanu usługi $unit. Przerwano."
        case "$state" in
            active|activating|deactivating|reloading)
                die "Aktualizacja trwa ($unit). Spróbuj ponownie po jej zakończeniu."
                ;;
        esac
    done
}

ensure_idle

if [[ $action == --system ]]; then
    if ! command -v jq >/dev/null; then
        warn "Brakuje jq. Usługa używa go do zapisu stanu i wyniku aktualizacji."
        [[ -t 0 ]] || die "Do instalacji jq potrzebny jest terminal. Uruchom instalator interaktywnie lub zainstaluj jq wcześniej."
        printf '  Pacman poprosi o potwierdzenie. Bazy pakietów nie zostaną odświeżone.\n'
        pacman -S --needed jq || die "Nie zainstalowano jq. Jeśli bazy są nieaktualne, wykonaj pełną aktualizację: sudo pacman -Syu --needed jq."
        command -v jq >/dev/null || die "Nie zainstalowano jq. Nie zmieniono konfiguracji usług."
        ensure_idle
    fi
    ok "Wymagane narzędzia są dostępne, w tym jq."
    step 2 "Instalacja plików i konfiguracji usług"
else
    step 1 "Wyłączenie harmonogramu i usunięcie usług"
fi

exec 9>/run/arch-auto-update.lock
flock -n 9 || die "Trwa inny przebieg aktualizacji systemu."
ensure_idle

trap 'error "Operacja systemowa nie została ukończona. Sprawdź komunikat powyżej."' ERR

if [[ $action == --uninstall || ! -f $unit_dir/$service ]] ||
    ! grep -Fxq 'EnvironmentFile=/etc/arch-auto-update.conf' "$unit_dir/$service"; then
    if [[ -e $unit_dir/$timer ]]; then
        systemctl disable --now "$timer"
    fi
    case "$(systemctl show -p ActiveState --value "$service")" in
        active|activating|deactivating|reloading)
            die "Aktualizacja właśnie wystartowała. Harmonogram zatrzymano; spróbuj po aktualizacji."
            ;;
    esac
fi

if [[ $action == --uninstall ]]; then
    rm -f -- "$unit_dir/$service" "$unit_dir/$timer" "$unit_dir/$panel_service" \
        /usr/local/bin/arch_auto_update.sh /usr/local/bin/arch_update_check.sh "$config" "$panel_log" \
        "$system_updater_dir/system-update" "$system_updater_dir/release-key.gpg" "$system_version"
    systemctl daemon-reload
    ok "Usługi systemowe usunięto. Widżet w Plasma pozostał bez zmian."
    exit
fi

config_tmp=$(mktemp /etc/.arch-auto-update.XXXXXXXX)
version_tmp=
trap 'rm -f -- "$config_tmp"; if [[ -n $version_tmp ]]; then rm -f -- "$version_tmp"; fi' EXIT
printf 'UPDATE_UID=%s\n' "$target_uid" > "$config_tmp"
chmod 644 "$config_tmp"
mv -fT -- "$config_tmp" "$config"
install -Dm755 "$src/arch_auto_update.sh" /usr/local/bin/arch_auto_update.sh
install -Dm755 "$package/contents/code/arch_update_check.py" /usr/local/bin/arch_update_check.sh
install -Dm755 "$src/systemd/system_update.py" "$system_updater_dir/system-update"
install -Dm644 "$src/systemd/release-key.gpg" "$system_updater_dir/release-key.gpg"
install -Dm644 "$src/systemd/$service" "$unit_dir/$service"
install -Dm644 "$src/systemd/$timer" "$unit_dir/$timer"
install -Dm644 "$src/systemd/$panel_service" "$unit_dir/$panel_service"
install -d -m755 -o root -g root "${panel_log%/*}"
install -m600 -o "$target_uid" /dev/null "$panel_log"
step 3 "Weryfikacja i przeładowanie systemd"
systemd-analyze verify "$unit_dir/$service" "$unit_dir/$timer" "$unit_dir/$panel_service"
systemctl daemon-reload
version_tmp=$(mktemp "${system_version}.XXXXXXXX")
printf '%s\n' "$version" > "$version_tmp"
chmod 644 "$version_tmp"
mv -fT -- "$version_tmp" "$system_version"
ok "Usługi systemowe zainstalowano."
printf '  Instalator nie uruchomił aktualizacji ani nie włączył harmonogramu.\n'
printf '  Jeśli chcesz korzystać z automatu, włącz go w panelu widżetu.\n'
