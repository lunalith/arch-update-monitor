#!/usr/bin/env bash
set -euo pipefail

root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)
recipe="$root/packaging/arch/PKGBUILD"
destination="$root/dist/arch"

version=$(python -c 'import json, sys
with open(sys.argv[1], encoding="utf-8") as metadata:
    print(json.load(metadata)["KPlugin"]["Version"])' \
    "$root/plasmoid/org.lunalith.updatemonitor/metadata.json")
[[ $version =~ ^[0-9]+(\.[0-9]+){1,2}$ ]] || { echo "Nieprawidłowa wersja widżetu." >&2; exit 1; }
grep -Fxq "pkgver=$version" "$recipe" || { echo "Ustaw pkgver=$version w PKGBUILD." >&2; exit 1; }

work=$(mktemp -d)
trap 'rm -f -- "$work/PKGBUILD" "$work/arch-update-monitor-$version.tar.gz"; find "$work/build" -depth -delete; rmdir -- "$work"' EXIT
mkdir -p "$destination" "$work/build"
tar --directory "$root" --sort=name --mtime=@0 --owner=0 --group=0 --numeric-owner \
    --exclude=__pycache__ --exclude='*.pyc' --transform="s,^,arch-update-monitor-$version/," \
    -cf - README.md LICENSE.txt arch_auto_update.sh build_zip.py install.sh \
    plasmoid/org.lunalith.updatemonitor \
    systemd/arch-auto-update.service systemd/arch-auto-update.timer systemd/arch-update-panel.service \
    systemd/session_lock.py tests packaging/arch/{arch-auto-update,sysusers,tmpfiles}.conf |
    gzip -n > "$work/arch-update-monitor-$version.tar.gz"
cp -- "$recipe" "$work/PKGBUILD"
cd "$work"
export PKGDEST="$destination" BUILDDIR="$work/build" SRCDEST="$work" LOGDEST="$work/build"
hash=$(LC_ALL=C makepkg --geninteg)
printf '\n%s\n' "$hash" >> PKGBUILD
makepkg "$@"
printf 'Pakiety: %s\n' "$destination"
