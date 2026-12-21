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
action=${1:---widget}
(( $# <= 1 )) || { echo "Podaj co najwyżej jeden tryb instalacji." >&2; exit 2; }

need() {
    local name
    for name; do
        command -v "$name" >/dev/null || { echo "Brak polecenia: $name. Wymagania są w README.md." >&2; exit 1; }
    done
}

if [[ $action != --uninstall ]] && ! grep -Fxq 'ID=arch' /etc/os-release; then
    echo "Ta paczka jest przeznaczona dla Arch Linux z KDE Plasma 6." >&2
    exit 1
fi

case "$action" in
    --widget|--with-system|--new-widget)
        (( EUID != 0 )) || { echo "Widżet instaluj jako użytkownik sesji KDE, bez sudo." >&2; exit 1; }
        need kpackagetool6 python3 checkupdates konsole
        (
            if [[ -n ${XDG_RUNTIME_DIR:-} ]]; then
                exec 8>>"$XDG_RUNTIME_DIR/arch-update-widget.lock"
                flock -n 8 || { echo "Inna instalacja widżetu już trwa." >&2; exit 1; }
            fi
            if [[ $action != --new-widget ]] &&
                ! kpackagetool6 -t Plasma/Applet -s "$widget" >/dev/null 2>&1 &&
                kpackagetool6 -t Plasma/Applet -s "$legacy_widget" >/dev/null 2>&1; then
                widget=$legacy_widget
                package="$src/plasmoid/$widget"
                if [[ ! -f $package/metadata.json ]]; then
                    echo "Aby zachować stary identyfikator, zbuduj i rozpakuj ZIP, a następnie uruchom jego instalator." >&2
                    exit 1
                fi
            fi
            if kpackagetool6 -t Plasma/Applet -s "$widget" >/dev/null 2>&1; then
                kpackagetool6 -t Plasma/Applet -u "$package"
            else
                kpackagetool6 -t Plasma/Applet -i "$package"
            fi
        )
        if [[ $action == --with-system ]]; then
            need sudo
            sudo -- /usr/bin/bash "$src/install.sh" --system
        fi
        exit
        ;;
    --system|--uninstall) ;;
    *) echo "Użycie: $0 [--widget | --with-system | --new-widget | --system | --uninstall]" >&2; exit 2 ;;
esac
(( EUID == 0 )) || { echo "Operacja systemowa wymaga sudo lub pkexec." >&2; exit 1; }

if [[ $action == --system ]]; then
    need systemctl systemd-analyze jq timeshift pacman pacdiff python3
    target_uid=${SUDO_UID:-${PKEXEC_UID:-}}
    if [[ ! $target_uid =~ ^[1-9][0-9]*$ ]] || ! getent passwd "$target_uid" >/dev/null; then
        echo "Uruchom sudo ./install.sh --system z konta użytkownika Plasma." >&2
        exit 1
    fi
    if [[ -e /etc/sudoers.d/99-pacman-paru || -L /etc/sudoers.d/99-pacman-paru ]]; then
        echo "Wykryto dawną regułę /etc/sudoers.d/99-pacman-paru. Sprawdź ją przez visudo przed instalacją; nie zmieniono konfiguracji." >&2
        exit 1
    fi
fi

for unit in "$service" "$panel_service"; do
    case "$(systemctl show -p ActiveState --value "$unit")" in
        active|activating|deactivating|reloading)
            echo "Aktualizacja trwa. Nie zmieniono konfiguracji." >&2
            exit 1
            ;;
    esac
done

if [[ $action == --uninstall || ! -f $unit_dir/$service ]] ||
    ! grep -Fxq 'EnvironmentFile=/etc/arch-auto-update.conf' "$unit_dir/$service"; then
    if [[ -e $unit_dir/$timer ]]; then
        systemctl disable --now "$timer"
    fi
    case "$(systemctl show -p ActiveState --value "$service")" in
        active|activating|deactivating|reloading)
            echo "Aktualizacja właśnie wystartowała. Harmonogram zatrzymano; spróbuj po aktualizacji." >&2
            exit 1
            ;;
    esac
fi

if [[ $action == --uninstall ]]; then
    rm -f -- "$unit_dir/$service" "$unit_dir/$timer" "$unit_dir/$panel_service" \
        /usr/local/bin/arch_auto_update.sh /usr/local/bin/arch_update_check.sh "$config" "$panel_log"
    systemctl daemon-reload
    exit
fi

config_tmp=$(mktemp /etc/.arch-auto-update.XXXXXXXX)
trap 'rm -f -- "$config_tmp"' EXIT
printf 'UPDATE_UID=%s\n' "$target_uid" > "$config_tmp"
chmod 644 "$config_tmp"
mv -fT -- "$config_tmp" "$config"
install -Dm755 "$src/arch_auto_update.sh" /usr/local/bin/arch_auto_update.sh
install -Dm755 "$package/contents/code/arch_update_check.py" /usr/local/bin/arch_update_check.sh
install -Dm644 "$src/systemd/$service" "$unit_dir/$service"
install -Dm644 "$src/systemd/$timer" "$unit_dir/$timer"
install -Dm644 "$src/systemd/$panel_service" "$unit_dir/$panel_service"
install -d -m755 -o root -g root "${panel_log%/*}"
install -m600 -o "$target_uid" /dev/null "$panel_log"
systemd-analyze verify "$unit_dir/$service" "$unit_dir/$timer" "$unit_dir/$panel_service"
systemctl daemon-reload
echo "Usługa zainstalowana. Instalator nie uruchamia aktualizacji ani nie włącza harmonogramu."
