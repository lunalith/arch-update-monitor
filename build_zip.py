#!/usr/bin/env python3
import argparse
import gettext
import io
import json
from pathlib import Path
import re
import subprocess
from tempfile import TemporaryDirectory
from zipfile import ZIP_DEFLATED, ZipFile, ZipInfo


ROOT = Path(__file__).resolve().parent
WIDGET = ROOT / "plasmoid/org.lunalith.updatemonitor"
LEGACY_ID = "org.patryk.updatemonitor"

def widget_metadata():
    metadata = WIDGET / "metadata.json"
    legacy_metadata = json.loads(metadata.read_text(encoding="utf-8"))
    if legacy_metadata["KPlugin"]["Id"] != WIDGET.name:
        raise SystemExit("The widget ID does not match its directory name.")
    version = legacy_metadata["KPlugin"]["Version"]
    if not re.fullmatch(r"[0-9]{1,6}(?:\.[0-9]{1,6}){1,2}", version):
        raise SystemExit(f"Invalid widget version: {version}")
    return metadata, legacy_metadata, version


def regular_bytes(path):
    if not path.is_file() or path.resolve() != path:
        raise SystemExit(f"Not a regular project file: {path.relative_to(ROOT)}")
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
            raise SystemExit(f"{destination.name} already exists with different contents. Bump the widget version.")
    print(destination)


def compile_translations(contents):
    catalogs = {"en": {}}
    for source in sorted((ROOT / "translations").glob("*.po")):
        target = contents / "locale" / source.stem / "LC_MESSAGES" / f"plasma_applet_{WIDGET.name}.mo"
        target.parent.mkdir(parents=True, exist_ok=True)
        subprocess.run(("msgfmt", "--check", "-o", target, source), check=True)
        with target.open("rb") as stream:
            # Reuse the validated MO entries for QML's per-widget language override.
            catalogs[source.stem] = {key: value for key, value in gettext.GNUTranslations(stream)._catalog.items()
                                     if isinstance(key, str) and key}
        yield target

    script = contents / "ui/TranslationCatalog.js"
    script.parent.mkdir(parents=True, exist_ok=True)
    script.write_text(".pragma library\nvar catalogs = " + json.dumps(catalogs) + ";\n", encoding="utf-8")
    yield script


def build(standalone=False):
    metadata, legacy_metadata, version = widget_metadata()
    legacy_metadata["KPlugin"]["Id"] = LEGACY_ID
    legacy_bytes = (json.dumps(legacy_metadata, ensure_ascii=False, indent=4) + "\n").encode()
    folder = f"arch-update-monitor-{version}"
    files = [ROOT / name for name in ("README.md", "LICENSE.txt", "install.sh")]
    files.append(metadata)
    for pattern in ("code/*.py", "config/*.xml", "config/*.qml", "images/*.svg", "ui/*.qml"):
        files.extend((WIDGET / "contents").glob(pattern))

    buffer = io.BytesIO()
    with ZipFile(buffer, "w", compression=ZIP_DEFLATED) as archive:
        for path in sorted(files):
            relative = path.relative_to(ROOT)
            if standalone and not path.is_relative_to(WIDGET):
                continue
            data = regular_bytes(path)
            name = path.relative_to(WIDGET).as_posix() if standalone else f"{folder}/{relative.as_posix()}"
            add(archive, name, data, 0o100755 if path.suffix == ".sh" else 0o100644)
            if not standalone and path.is_relative_to(WIDGET):
                compat = Path("plasmoid") / LEGACY_ID / path.relative_to(WIDGET)
                add(archive, f"{folder}/{compat.as_posix()}", legacy_bytes if path == metadata else data, 0o100644)

        with TemporaryDirectory() as directory:
            contents = Path(directory)
            for generated in compile_translations(contents):
                relative = Path("contents") / generated.relative_to(contents)
                data = generated.read_bytes()
                if standalone:
                    add(archive, relative.as_posix(), data, 0o100644)
                else:
                    add(archive, f"{folder}/plasmoid/{WIDGET.name}/{relative.as_posix()}", data, 0o100644)
                    compat = relative.with_name(f"plasma_applet_{LEGACY_ID}.mo") if generated.suffix == ".mo" else relative
                    add(archive, f"{folder}/plasmoid/{LEGACY_ID}/{compat.as_posix()}", data, 0o100644)

    save(f"{folder}.{'plasmoid' if standalone else 'zip'}", buffer.getvalue())


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description="Build the Arch Update Monitor widget.")
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--plasmoid", action="store_true", help="Build a standalone Plasma package.")
    mode.add_argument("--compile-locales", type=Path, metavar="CONTENTS", help="Generate translation files in a widget's contents directory.")
    args = parser.parse_args()
    if args.compile_locales is not None:
        for catalog in compile_translations(args.compile_locales):
            print(catalog)
    else:
        build(args.plasmoid)
