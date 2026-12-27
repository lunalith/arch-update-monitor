#!/usr/bin/env bash
set -euo pipefail
export LC_ALL=C

root=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)
destination=${1:-"$root/dist"}
version=$(python3 -c 'import json, sys
with open(sys.argv[1], encoding="utf-8") as metadata:
    print(json.load(metadata)["KPlugin"]["Version"])' \
    "$root/plasmoid/org.lunalith.updatemonitor/metadata.json")
[[ $version =~ ^[0-9]+(\.[0-9]+){1,2}$ ]] || { echo "Invalid widget version." >&2; exit 1; }

mkdir -p "$destination"
archive="$destination/arch-update-monitor-$version.tar"
tar --directory "$root" --format=ustar --sort=name --mtime=@0 --owner=0 --group=0 --numeric-owner \
    --mode='a=rX,u+w' \
    --exclude=__pycache__ --exclude='*.pyc' --transform="s,^,arch-update-monitor-$version/," \
    -cf "$archive" README.md LICENSE.txt arch_auto_update.sh build_zip.py install.sh \
    plasmoid/org.lunalith.updatemonitor translations \
    systemd/arch-auto-update.service systemd/arch-auto-update.timer systemd/arch-update-panel.service \
    systemd/session_lock.py tests/test_update_safety.py packaging/arch/{arch-auto-update,sysusers,tmpfiles}.conf
printf '%s\n' "$archive"
