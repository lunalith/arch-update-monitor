#!/usr/bin/env bash
set -euo pipefail

root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)
recipe="$root/packaging/arch/PKGBUILD"
destination="$root/dist/arch"

work=$(mktemp -d)
trap 'find "$work" -depth -delete' EXIT
mkdir -p "$destination" "$work/build"
archive=$(bash "$root/packaging/arch/source.sh" "$work")
version=${archive##*/arch-update-monitor-}
version=${version%.tar}
grep -Fxq "pkgver=$version" "$recipe" || { echo "Ustaw pkgver=$version w PKGBUILD." >&2; exit 1; }
sed '/^source=/d; /^sha256sums=/d' "$recipe" > "$work/PKGBUILD"
printf '\n%s\n' 'source=("$_srcdir.tar")' >> "$work/PKGBUILD"
cd "$work"
export PKGDEST="$destination" BUILDDIR="$work/build" SRCDEST="$work" LOGDEST="$work/build"
hash=$(LC_ALL=C makepkg --geninteg)
printf '\n%s\n' "$hash" >> PKGBUILD
makepkg "$@"
printf 'Pakiety: %s\n' "$destination"
