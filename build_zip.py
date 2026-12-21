#!/usr/bin/env python3
import io
import json
from pathlib import Path
import re
from zipfile import ZIP_DEFLATED, ZipFile, ZipInfo


ROOT = Path(__file__).resolve().parent
WIDGET = ROOT / "plasmoid/org.lunalith.updatemonitor"
LEGACY_ID = "org.patryk.updatemonitor"


def build():
    metadata = WIDGET / "metadata.json"
    legacy_metadata = json.loads(metadata.read_text(encoding="utf-8"))
    if legacy_metadata["KPlugin"]["Id"] != WIDGET.name:
        raise SystemExit("Identyfikator widżetu nie pasuje do nazwy katalogu.")
    version = legacy_metadata["KPlugin"]["Version"]
    legacy_metadata["KPlugin"]["Id"] = LEGACY_ID
    legacy_bytes = (json.dumps(legacy_metadata, ensure_ascii=False, indent=4) + "\n").encode()
    if not re.fullmatch(r"[0-9]{1,6}(?:\.[0-9]{1,6}){1,2}", version):
        raise SystemExit(f"Nieprawidłowa wersja widżetu: {version}")
    folder = f"arch-update-monitor-{version}"
    files = [ROOT / name for name in (
        "README.md", "LICENSE.txt", "install.sh", "arch_auto_update.sh",
        "systemd/arch-auto-update.service", "systemd/arch-auto-update.timer",
        "systemd/arch-update-panel.service",
    )]
    files.append(metadata)
    for pattern in ("code/*.py", "config/*.xml", "config/*.qml", "images/*.svg", "ui/*.qml"):
        files.extend((WIDGET / "contents").glob(pattern))

    buffer = io.BytesIO()
    with ZipFile(buffer, "w", compression=ZIP_DEFLATED) as archive:
        def add(relative, data, mode):
            entry = ZipInfo(f"{folder}/{relative.as_posix()}")
            entry.create_system = 3
            entry.external_attr = mode << 16
            archive.writestr(entry, data, compress_type=ZIP_DEFLATED)

        for path in sorted(files):
            relative = path.relative_to(ROOT)
            if not path.is_file() or path.resolve() != path:
                raise SystemExit(f"Brak zwykłego pliku w katalogu projektu: {relative}")
            data = path.read_bytes()
            add(relative, data, 0o100755 if path.suffix == ".sh" else 0o100644)
            if path.is_relative_to(WIDGET):
                compat = Path("plasmoid") / LEGACY_ID / path.relative_to(WIDGET)
                add(compat, legacy_bytes if path == metadata else data, 0o100644)

    destination = ROOT / "dist" / f"{folder}.zip"
    destination.parent.mkdir(exist_ok=True)
    payload = buffer.getvalue()
    try:
        with destination.open("xb") as stream:
            stream.write(payload)
    except FileExistsError:
        if destination.read_bytes() != payload:
            raise SystemExit(f"{destination.name} już istnieje i ma inną zawartość. Podnieś wersję widżetu.")
    print(destination)


if __name__ == "__main__":
    build()
