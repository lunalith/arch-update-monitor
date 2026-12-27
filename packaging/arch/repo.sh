#!/usr/bin/env bash
set -euo pipefail
export LC_ALL=C

if [[ $# != 4 ]]; then
    echo "Usage: bash repo.sh OUTPUT SIGNING_FINGERPRINT WIDGET_PACKAGE SYSTEM_PACKAGE" >&2
    exit 2
fi
output=$(realpath -m -- "$1")
fingerprint=${2^^}
shift 2
[[ $fingerprint =~ ^[0-9A-F]{40}$ ]] || { echo 'Use the full PGP fingerprint.' >&2; exit 2; }
[[ ! -e $output && ! -L $output ]] || { echo 'Output must not already exist.' >&2; exit 2; }

work=$(mktemp -d)
trap 'find "$work" -depth -delete' EXIT
mkdir -p "$work/site/beta"
gpg --no-options --batch --export "$fingerprint" > "$work/site/lunalith-beta.gpg"
[[ -s $work/site/lunalith-beta.gpg ]]
names=()
versions=()
packages=()
for file; do
    base=${file##*/}
    [[ $base =~ ^[a-zA-Z0-9._:+-]+\.pkg\.tar\.zst$ ]]
    cp -- "$file" "$file.sig" "$work/site/beta/"
    package="$work/site/beta/$base"
    gpgv --keyring "$work/site/lunalith-beta.gpg" "$package.sig" "$package"
    read -r name version < <(pacman -Qp -- "$package")
    names+=("$name")
    versions+=("$version")
    packages+=("$package")
done
if [[ ${names[*]} != 'arch-update-monitor arch-update-monitor-system' ||
      ${versions[0]} != "${versions[1]}" ||
      ! ${versions[0]} =~ ^1:0\.[0-9]+\.[0-9]+-[0-9]+(\.[0-9]+)?$ ]]; then
    echo 'Expected both Arch Update Monitor packages from the same beta release.' >&2
    exit 1
fi

db="$work/site/beta/lunalith-beta"
repo-add --sign --key "$fingerprint" --include-sigs "$db.db.tar.gz" "${packages[@]}"
for type in db files; do
    gpgv --keyring "$work/site/lunalith-beta.gpg" "$db.$type.tar.gz.sig" "$db.$type.tar.gz"
    rm -- "$db.$type" "$db.$type.sig"
    mv -- "$db.$type.tar.gz" "$db.$type"
    mv -- "$db.$type.tar.gz.sig" "$db.$type.sig"
done
touch "$work/site/.nojekyll"
mv -T -- "$work/site" "$output"
printf 'Signed repository: %s (%s)\n' "$output" "${versions[0]}"
