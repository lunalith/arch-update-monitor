#!/usr/bin/python3
import argparse
import fcntl
import hashlib
import io
import json
import os
from pathlib import Path, PurePosixPath
import re
import shutil
import stat
import subprocess
import sys
from tempfile import TemporaryDirectory, mkdtemp
from urllib.parse import urlsplit
from urllib.request import HTTPRedirectHandler, Request, build_opener
from zipfile import BadZipFile, ZIP_DEFLATED, ZIP_STORED, ZipFile

from arch_update_check import PANEL_UNIT, UNIT, manual_lock, unit_properties


APPLETS = {"org.lunalith.updatemonitor", "org.patryk.updatemonitor"}
REPO = "kurzejapatryk/arch-update-monitor"
MAX_ZIP = 5 * 1024 * 1024
MAX_CONTENTS = 15 * 1024 * 1024
HOSTS = {"api.github.com", "github.com", "release-assets.githubusercontent.com", "objects.githubusercontent.com"}
ACTIVE_STATES = {"activating", "active", "deactivating", "reloading"}
SYSTEM_UPDATER = "/usr/local/lib/arch-update-monitor/system-update"


class GitHubRedirects(HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        destination = urlsplit(newurl)
        if (destination.scheme != "https" or destination.hostname not in HOSTS
                or destination.port not in {None, 443} or destination.username is not None):
            raise ValueError("GitHub przekierował pobieranie poza zaufane adresy.")
        return super().redirect_request(req, fp, code, msg, headers, newurl)


def fetch(url, limit, accept):
    request = Request(url, headers={"Accept": accept, "User-Agent": "arch-update-monitor"})
    with build_opener(GitHubRedirects()).open(request, timeout=15) as response:
        body = response.read(limit + 1)
    if len(body) > limit:
        raise ValueError("Odpowiedź GitHub przekracza dozwolony rozmiar.")
    return body


def version_key(version):
    if not isinstance(version, str) or not re.fullmatch(r"[0-9]{1,6}(?:\.[0-9]{1,6}){1,2}", version):
        raise ValueError("Nierozpoznany format wersji widżetu.")
    parts = tuple(map(int, version.split(".")))
    return (*parts, *([0] * (3 - len(parts))))


def installed_version(package):
    metadata = json.loads((package / "metadata.json").read_text(encoding="utf-8"))
    plugin = metadata["KPlugin"]
    if package.name not in APPLETS or plugin["Id"] != package.name or metadata["KPackageStructure"] != "Plasma/Applet":
        raise ValueError("Paczka nie zawiera właściwego widżetu Plasma.")
    version_key(plugin["Version"])
    return plugin["Version"]


def latest_release(current):
    release = json.loads(fetch(f"https://api.github.com/repos/{REPO}/releases/latest",
                               512 * 1024, "application/vnd.github+json"))
    tag = release["tag_name"]
    if release["draft"] or release["prerelease"] or not isinstance(tag, str) or not tag.startswith("v"):
        raise ValueError("GitHub nie zwrócił stabilnego wydania widżetu.")
    version = tag[1:]
    system_name = f"arch-update-monitor-system-{version}.zip"
    names = [asset["name"] for asset in release["assets"]]
    system = {"systemVersion": version} if names.count(system_name) == names.count(system_name + ".sig") == 1 else {}
    if version_key(version) <= version_key(current):
        return None, system
    folder = f"arch-update-monitor-{version}"
    name = f"{folder}.zip"
    assets = [asset for asset in release["assets"] if asset["name"] == name]
    if len(assets) != 1:
        raise ValueError("Wydanie nie zawiera oczekiwanego ZIP-a.")
    size, digest = assets[0]["size"], assets[0]["digest"] or ""
    if type(size) is not int or not 0 < size <= MAX_ZIP or not re.fullmatch(r"sha256:[0-9a-f]{64}", digest):
        raise ValueError("GitHub nie podał poprawnego rozmiaru lub sumy SHA-256 paczki.")
    return (version, folder, size, digest.removeprefix("sha256:")), system


def extract_widget(data, folder, version, destination):
    prefix = f"{folder}/plasmoid/{destination.name}/"
    seen = set()
    total = 0
    with ZipFile(io.BytesIO(data)) as archive:
        if len(archive.infolist()) > 512:
            raise ValueError("ZIP zawiera zbyt wiele plików.")
        for entry in archive.infolist():
            if not entry.filename.startswith(prefix):
                continue
            relative = entry.filename.removeprefix(prefix)
            path = PurePosixPath(relative)
            mode = stat.S_IFMT(entry.external_attr >> 16)
            if (not path.parts or path.as_posix() != relative or path.is_absolute()
                    or any(not re.fullmatch(r"[A-Za-z0-9_][A-Za-z0-9_.-]*", part) for part in path.parts)
                    or (relative != "metadata.json" and (path.parts[0] != "contents" or len(path.parts) < 2))
                    or mode not in {0, stat.S_IFREG} or path in seen or entry.flag_bits & 1
                    or entry.compress_type not in {ZIP_STORED, ZIP_DEFLATED}):
                raise ValueError("ZIP zawiera niedozwoloną ścieżkę lub typ pliku widżetu.")
            seen.add(path)
            total += entry.file_size
            if total > MAX_CONTENTS:
                raise ValueError("Pliki widżetu przekraczają dozwolony rozmiar.")
            target = destination.joinpath(*path.parts)
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_bytes(archive.read(entry))
    for required in ("metadata.json", "contents/ui/main.qml", "contents/code/widget_update.py"):
        if PurePosixPath(required) not in seen:
            raise ValueError(f"W paczce brakuje pliku {required}.")
    if installed_version(destination) != version:
        raise ValueError("Wersja widżetu w paczce nie zgadza się z wydaniem.")


def acquire(lock):
    try:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except BlockingIOError:
        return False
    return True


def packages_busy():
    return any(unit_properties(unit, "LoadState", "ActiveState").get("ActiveState") in ACTIVE_STATES
               for unit in (UNIT, PANEL_UNIT))


def install_package(package, staged, version, staging):
    backup_root = Path(mkdtemp(prefix=".update-monitor-backup-", dir=package.parent))
    backup = backup_root / package.name
    keep_backup = False
    try:
        shutil.copytree(package, backup, symlinks=True)
        try:
            result = subprocess.run(
                ("/usr/bin/kpackagetool6", "-t", "Plasma/Applet", "--packageroot", str(package.parent),
                 "-u", str(staged)), capture_output=True, text=True, timeout=45, check=False,
            )
            if result.returncode:
                detail = (result.stderr.strip() or result.stdout.strip())[-500:]
                raise ValueError(detail or f"kpackagetool6 zakończył się kodem {result.returncode}.")
            if installed_version(package) != version:
                raise ValueError("KPackage nie zainstalował oczekiwanej wersji widżetu.")
        except (OSError, ValueError, KeyError, TypeError, subprocess.TimeoutExpired):
            try:
                if package.exists() or package.is_symlink():
                    package.rename(staging / "failed")
                backup.rename(package)
            except OSError as error:
                keep_backup = True
                raise OSError(f"Nie przywrócono widżetu. Kopia znajduje się w {backup}: {error}") from error
            raise
    finally:
        if not keep_backup:
            shutil.rmtree(backup_root)


def update(package, apply):
    if os.geteuid() == 0:
        raise ValueError("Widżet aktualizuje się tylko na koncie użytkownika, bez sudo.")
    data_home = Path(os.environ.get("XDG_DATA_HOME") or Path.home() / ".local/share")
    expected = data_home / "plasma/plasmoids" / package.name
    if package.name not in APPLETS or expected.is_symlink() or package != expected.resolve():
        raise ValueError("Automatyczna aktualizacja jest dostępna tylko dla widżetu zainstalowanego w katalogu użytkownika.")
    runtime = Path(os.environ["XDG_RUNTIME_DIR"])
    fd = os.open(runtime / "arch-update-widget.lock", os.O_CREAT | os.O_RDWR | os.O_NOFOLLOW, 0o600)
    with os.fdopen(fd, "r+") as lock:
        if not acquire(lock):
            return {"state": "deferred"}
        current = installed_version(package)
        release, system = latest_release(current)
        if release is None:
            return {"state": "current", "version": current, **system}
        version, folder, size, digest = release
        if not apply:
            return {"state": "available", "version": version, **system}

        payload = fetch(f"https://github.com/{REPO}/releases/download/v{version}/{folder}.zip",
                        size, "application/octet-stream")
        if len(payload) != size or hashlib.sha256(payload).hexdigest() != digest:
            raise ValueError("Rozmiar lub suma SHA-256 ZIP-a nie zgadza się z wydaniem GitHub.")
        with manual_lock() as packages, TemporaryDirectory(prefix=".update-monitor-", dir=package.parent) as tmp:
            if not acquire(packages) or packages_busy():
                return {"state": "deferred", "version": version, **system}
            staging = Path(tmp)
            staged = staging / package.name
            extract_widget(payload, folder, version, staged)
            install_package(package, staged, version, staging)
        return {"state": "installed", "version": version, **system}


def update_system(version):
    version_key(version)
    if os.geteuid() == 0:
        raise ValueError("Uruchom aktualizację usług z konta użytkownika.")
    if not os.access(SYSTEM_UPDATER, os.X_OK):
        raise ValueError("Najpierw zainstaluj obsługę podpisanych aktualizacji: sudo bash install.sh --system.")
    with manual_lock() as packages:
        if not acquire(packages) or packages_busy():
            raise ValueError("Poczekaj na zakończenie aktualizacji pakietów.")
        result = subprocess.run(("/usr/bin/pkexec", "--disable-internal-agent", SYSTEM_UPDATER, version),
                                capture_output=True, text=True, check=False)
        if result.returncode:
            detail = result.stderr.strip()
            if result.returncode in {126, 127}:
                raise ValueError(detail or "Nie potwierdzono operacji lub odmówiono dostępu.")
            raise ValueError(detail or f"Instalator usług zakończył się kodem {result.returncode}.")
    return {"state": "installed", "version": version}


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description="Aktualizacja zainstalowanego widżetu z GitHub Releases.")
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--apply", action="store_true", help="Zainstaluj znalezione stabilne wydanie.")
    mode.add_argument("--apply-system", metavar="WERSJA", help="Potwierdź instalację podpisanego pakietu usług.")
    args = parser.parse_args()
    try:
        result = (update_system(args.apply_system) if args.apply_system is not None
                  else update(Path(__file__).resolve().parents[2], args.apply))
    except (OSError, ValueError, KeyError, TypeError, BadZipFile, subprocess.TimeoutExpired) as error:
        sys.exit(f"Aktualizacja widżetu: {error}")
    print(json.dumps(result, ensure_ascii=False))
