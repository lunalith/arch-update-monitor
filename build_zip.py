#!/usr/bin/env python3
import argparse
import io
import json
from pathlib import Path
import re
from zipfile import ZIP_DEFLATED, ZipFile, ZipInfo


ROOT = Path(__file__).resolve().parent
WIDGET = ROOT / "plasmoid/org.lunalith.updatemonitor"
LEGACY_ID = "org.patryk.updatemonitor"
SYSTEM_FILES = {
    "arch_auto_update.sh": ROOT / "arch_auto_update.sh",
    "arch_update_check.py": WIDGET / "contents/code/arch_update_check.py",
    "system_update.py": ROOT / "systemd/system_update.py",
    **{name: ROOT / "systemd" / name
       for name in ("arch-auto-update.service", "arch-update-panel.service", "arch-auto-update.timer")},
}

def widget_metadata():
    metadata = WIDGET / "metadata.json"
    legacy_metadata = json.loads(metadata.read_text(encoding="utf-8"))
    if legacy_metadata["KPlugin"]["Id"] != WIDGET.name:
        raise SystemExit("Identyfikator widżetu nie pasuje do nazwy katalogu.")
    version = legacy_metadata["KPlugin"]["Version"]
    if not re.fullmatch(r"[0-9]{1,6}(?:\.[0-9]{1,6}){1,2}", version):
        raise SystemExit(f"Nieprawidłowa wersja widżetu: {version}")
    return metadata, legacy_metadata, version


def regular_bytes(path):
    if not path.is_file() or path.resolve() != path:
        raise SystemExit(f"Brak zwykłego pliku w katalogu projektu: {path.relative_to(ROOT)}")
    return path.read_bytes()


def add(archive, name, data, mode):
    entry = ZipInfo(name)
    entry.create_system = 3
    entry.external_attr = mode << 16
    archive.writestr(entry, data, compress_type=ZIP_DEFLATED)


def save(name, payload):
    destination = ROOT / "dist" / name
    destination.parent.mkdir(exist_ok=True)
    try:
        with destination.open("xb") as stream:
            stream.write(payload)
    except FileExistsError:
        if destination.read_bytes() != payload:
            raise SystemExit(f"{destination.name} już istnieje i ma inną zawartość. Podnieś wersję widżetu.")
    print(destination)


def build():
    metadata, legacy_metadata, version = widget_metadata()
    legacy_metadata["KPlugin"]["Id"] = LEGACY_ID
    legacy_bytes = (json.dumps(legacy_metadata, ensure_ascii=False, indent=4) + "\n").encode()
    folder = f"arch-update-monitor-{version}"
    files = [ROOT / name for name in (
        "README.md", "LICENSE.txt", "install.sh", "arch_auto_update.sh",
        "systemd/arch-auto-update.service", "systemd/arch-auto-update.timer",
        "systemd/arch-update-panel.service", "systemd/system_update.py", "systemd/release-key.gpg",
    )]
    files.append(metadata)
    for pattern in ("code/*.py", "config/*.xml", "config/*.qml", "images/*.svg", "ui/*.qml"):
        files.extend((WIDGET / "contents").glob(pattern))

    buffer = io.BytesIO()
    with ZipFile(buffer, "w", compression=ZIP_DEFLATED) as archive:
        for path in sorted(files):
            relative = path.relative_to(ROOT)
            data = regular_bytes(path)
            add(archive, f"{folder}/{relative.as_posix()}", data, 0o100755 if path.suffix == ".sh" else 0o100644)
            if path.is_relative_to(WIDGET):
                compat = Path("plasmoid") / LEGACY_ID / path.relative_to(WIDGET)
                add(archive, f"{folder}/{compat.as_posix()}", legacy_bytes if path == metadata else data, 0o100644)

    save(f"{folder}.zip", buffer.getvalue())


def build_system():
    _, _, version = widget_metadata()
    buffer = io.BytesIO()
    with ZipFile(buffer, "w", compression=ZIP_DEFLATED) as archive:
        add(archive, "VERSION", (version + "\n").encode("ascii"), 0o100644)
        for name, path in sorted(SYSTEM_FILES.items()):
            add(archive, name, regular_bytes(path), 0o100644)
    save(f"arch-update-monitor-system-{version}.zip", buffer.getvalue())


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description="Zbuduj pakiet wydania Lunalith.")
    parser.add_argument("--system", action="store_true", help="Zbuduj osobny pakiet do lokalnego podpisania.")
    args = parser.parse_args()
    if args.system:
        build_system()
    else:
        build()
