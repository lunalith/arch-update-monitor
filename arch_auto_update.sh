#!/usr/bin/bash
set -Eeuo pipefail
export PATH=/usr/bin
umask 022

[[ $EUID -eq 0 ]] || { echo "Uruchom przez systemctl jako root." >&2; exit 1; }
mode=${1:-}
[[ -z $mode || $mode == --panel-pacman ]] || { echo "Nieznany tryb aktualizacji." >&2; exit 2; }

if [[ -z $mode ]]; then
    if [[ ! ${UPDATE_UID:-} =~ ^[1-9][0-9]*$ ]] || ! account=$(getent passwd "$UPDATE_UID"); then
        echo "Nie wskazano konta użytkownika w /etc/arch-auto-update.conf." >&2
        exit 1
    fi
    IFS=: read -r user _ uid _ _ home _ <<< "$account"
    [[ $uid == "$UPDATE_UID" && $home = /* ]] || { echo "Nieprawidłowe konto aktualizacji." >&2; exit 1; }
    runtime=/run/user/$uid
fi
state_dir=${STATE_DIRECTORY:-/var/lib/arch-auto-update}
install -d -m755 "$state_dir"
exec 9>/run/arch-auto-update.lock
if ! flock -n -E 75 9; then
    echo "Nie uzyskano blokady: inny przebieg aktualizacji może nadal trwać." >&2
    exit 75
fi

started=$(date +%s)
phase=waiting
official=0
pacnew=0
declare -a warnings=()

notify() {
    local urgency=$1 message=$2
    printf '%s\n' "$message"
    if [[ -z $mode && -S $runtime/bus ]]; then
        timeout 5s runuser -u "$user" -- env HOME="$home" XDG_RUNTIME_DIR="$runtime" \
            DBUS_SESSION_BUS_ADDRESS="unix:path=$runtime/bus" \
            notify-send -a "Aktualizacje systemu" -u "$urgency" "Aktualizacje systemu" "$message" \
            || echo "Nie udało się dostarczyć powiadomienia KDE." >&2
    fi
}

write_state() {
    local state=$1 message=$2 finished=${3:-0} tmp
    [[ -z $mode ]] || return 0
    tmp=$(mktemp "$state_dir/.state.XXXXXXXX")
    if jq -n --arg phase "$phase" --arg state "$state" --arg message "$message" \
        --argjson started "$started" --argjson finished "$finished" \
        --argjson official "$official" --argjson pacnew "$pacnew" \
        '{phase:$phase,state:$state,message:$message,started:$started,finished:$finished,
          official:$official,pacnew:$pacnew}' > "$tmp" &&
        chmod 644 "$tmp" && mv -fT "$tmp" "$state_dir/state.json"; then
        return
    fi
    rm -f -- "$tmp"
    return 1
}

fail() {
    trap - ERR
    local message=$1
    write_state failed "$message" "$(date +%s)" || echo "Nie można zapisać stanu aktualizacji." >&2
    if [[ -z $mode ]]; then
        notify critical "Aktualizacja nieudana: $message Szczegóły w dzienniku arch-auto-update.service."
    else
        notify critical "Aktualizacja nieudana: $message"
    fi
    exit 1
}
trap 'fail "Błąd w etapie $phase (linia $LINENO, kod $?)."' ERR

step() {
    phase=$1
    echo "==> $2"
    write_state running ""
}

changed_packages() {
    awk 'FILENAME == ARGV[1] {previous[$1] = $2; next}
         !($1 in previous) || previous[$1] != $2 {count++}
         END {print count+0}' "$1" "$2"
}

work=$(mktemp -d)
trap 'rm -f -- "$work/before" "$work/after"; rmdir -- "$work"' EXIT

step waiting "Oczekiwanie na bazę pacmana"
db_path=$(pacman-conf DBPath)
[[ $db_path = /* ]] || fail "Nieprawidłowa ścieżka bazy pacmana."
for ((waited=0; waited<300; waited+=5)); do
    [[ -e ${db_path%/}/db.lck ]] || break
    sleep 5
done
[[ ! -e ${db_path%/}/db.lck ]] || fail "Baza pacmana nadal jest zablokowana (db.lck)."

step snapshot "Kopia Timeshift przed aktualizacją"
timeout 300s timeshift --create --scripted --tags D \
    || fail "Nie utworzono kopii Timeshift; nie rozpoczęto instalacji."

step official "Aktualizacja oficjalnych repozytoriów"
pacman -Q > "$work/before"
rc=0
/usr/bin/python3 -I /usr/lib/arch-update-monitor/pacman_update.py || rc=$?
pacman -Q > "$work/after"
official=$(changed_packages "$work/before" "$work/after")
(( rc == 0 )) || fail "Nie potwierdzono poprawnego przebiegu aktualizacji pacmana (kod $rc). Sprawdź log przed restartem."

if [[ -z $mode ]] && command -v flatpak >/dev/null; then
    step flatpak "Aktualizacja Flatpak"
    flatpak update --system -y --noninteractive || warnings+=("Flatpak: system (kod $?)")
    runuser -u "$user" -- env HOME="$home" flatpak update --user -y --noninteractive \
        || warnings+=("Flatpak: użytkownik (kod $?)")
fi

step report "Podsumowanie"
if output=$(pacdiff -o); then
    if [[ -n $output ]]; then
        printf '%s\n' "$output"
        pacnew=$(awk 'NF {count++} END {print count+0}' <<< "$output")
    fi
else
    warnings+=("raport pacdiff")
fi

message="Zmieniono pakiety pacmana: $official."
if (( pacnew > 0 )); then
    message+=" Pliki do sprawdzenia przez pacdiff: $pacnew."
fi
if [[ ! -d /usr/lib/modules/$(uname -r) ]]; then
    message+=" Zmieniono jądro. Przed restartem sprawdź wynik budowania initramfs."
fi
if (( ${#warnings[@]} )); then
    message+=" Nieudane etapy: ${warnings[*]}."
    write_state warning "$message" "$(date +%s)"
    notify critical "$message"
    exit 2
fi
write_state success "$message" "$(date +%s)"
notify normal "$message"
