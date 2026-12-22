#!/usr/bin/python3 -I
import argparse
import fcntl
import os
from pathlib import Path
import re
import stat
import subprocess
import sys
from tempfile import NamedTemporaryFile, TemporaryDirectory
from urllib.parse import urlsplit
from urllib.request import HTTPRedirectHandler, Request, build_opener
from zipfile import BadZipFile, ZipFile


RELEASES = "https://github.com/kurzejapatryk/arch-update-monitor/releases/download"
FINGERPRINT = "F60C6F6F0412FE4649C1B0D1D863B9B33996F62C"
TRUST = Path("/usr/local/lib/arch-update-monitor/release-key.gpg")
VERSION = Path("/var/lib/arch-auto-update/system-version")
LOCK = Path("/run/arch-auto-update.lock")
HOSTS = {"github.com", "release-assets.githubusercontent.com", "objects.githubusercontent.com"}
ACTIVE = {"active", "activating", "deactivating", "reloading"}
UNITS = ("arch-auto-update.service", "arch-update-panel.service", "arch-auto-update.timer")
FILES = {
    "arch_auto_update.sh": (Path("/usr/local/bin/arch_auto_update.sh"), 0o755),
    "arch_update_check.py": (Path("/usr/local/bin/arch_update_check.sh"), 0o755),
    "system_update.py": (TRUST.with_name("system-update"), 0o755),
    **{name: (Path("/etc/systemd/system") / name, 0o644) for name in UNITS},
}
MAX_ZIP = 1024 * 1024


class ReleaseRedirects(HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        destination = urlsplit(newurl)
        if (destination.scheme != "https" or destination.hostname not in HOSTS
                or destination.port not in {None, 443} or destination.username is not None):
            raise ValueError("Pobieranie przekierowano poza zaufane adresy GitHub.")
        return super().redirect_request(req, fp, code, msg, headers, newurl)


def version_key(version):
    if not re.fullmatch(r"[0-9]{1,6}(?:\.[0-9]{1,6}){1,2}", version):
        raise ValueError("Nieprawidłowa wersja pakietu usług.")
    parts = tuple(map(int, version.split(".")))
    return parts + (0,) * (3 - len(parts))


def root_file(path):
    info = path.lstat()
    if not stat.S_ISREG(info.st_mode) or info.st_uid != 0 or info.st_mode & 0o022:
        raise ValueError(f"Oczekiwano zwykłego pliku administratora: {path}")
    return info


def download(url, destination, limit):
    request = Request(url, headers={"User-Agent": "Lunalith-System-Update"})
    with build_opener(ReleaseRedirects()).open(request, timeout=15) as response:
        content = response.read(limit + 1)
    if not 0 < len(content) <= limit:
        raise ValueError("Nieprawidłowy rozmiar pakietu lub podpisu.")
    destination.write_bytes(content)


def run(*args, timeout=20):
    result = subprocess.run(args, stdin=subprocess.DEVNULL, capture_output=True,
                            text=True, timeout=timeout, check=False)
    if result.returncode:
        raise ValueError((result.stderr.strip() or result.stdout.strip())[-600:]
                         or f"Polecenie zakończyło się kodem {result.returncode}.")
    return result.stdout


def verify_signature(bundle, signature):
    root_file(TRUST)
    result = run("/usr/bin/gpgv", "--homedir", str(bundle.parent), "--keyring", str(TRUST),
                 "--status-fd", "1", str(signature), str(bundle))
    signers = [line.split()[2] for line in result.splitlines() if line.startswith("[GNUPG:] VALIDSIG ")]
    if signers != [FINGERPRINT]:
        raise ValueError("Podpis nie pochodzi od zaufanego wydawcy Lunalith.")


def read_bundle(bundle, version):
    expected = {*FILES, "VERSION"}
    with ZipFile(bundle) as archive:
        entries = archive.infolist()
        if len(entries) != len(expected) or {entry.filename for entry in entries} != expected:
            raise ValueError("Pakiet usług zawiera nieoczekiwane pliki.")
        if sum(entry.file_size for entry in entries) > MAX_ZIP:
            raise ValueError("Rozpakowany pakiet usług jest zbyt duży.")
        for entry in entries:
            if stat.S_IFMT(entry.external_attr >> 16) != stat.S_IFREG:
                raise ValueError("Pakiet usług zawiera niedozwolony typ pliku.")
        if archive.read("VERSION") != (version + "\n").encode("ascii"):
            raise ValueError("Wersja podpisanego pakietu nie zgadza się z wydaniem.")
        return {name: archive.read(name) for name in FILES}


def write_file(path, contents, mode):
    with NamedTemporaryFile(prefix=".lunalith-", dir=path.parent, delete=False) as stream:
        staging = Path(stream.name)
        try:
            os.fchmod(stream.fileno(), mode)
            stream.write(contents)
            stream.close()
            staging.replace(path)
        finally:
            staging.unlink(missing_ok=True)


def ensure_idle():
    for unit in UNITS[:2]:
        state = run("/usr/bin/systemctl", "show", unit, "-p", "ActiveState", "--value").strip()
        if not state or state in ACTIVE:
            raise ValueError("Aktualizacja pakietów trwa lub nie można sprawdzić jej stanu.")


def install_files(contents, version, staging):
    for name in UNITS:
        (staging / name).write_bytes(contents[name])
    run("/usr/bin/systemd-analyze", "verify", *(str(staging / name) for name in UNITS))
    replacements = [(path, contents[name], mode) for name, (path, mode) in FILES.items()]
    replacements.append((VERSION, (version + "\n").encode("ascii"), 0o644))
    previous = {}
    for path, _, _ in replacements:
        mode = stat.S_IMODE(root_file(path).st_mode)
        previous[path] = (path.read_bytes(), mode)
    changed = []
    try:
        for path, data, mode in replacements:
            write_file(path, data, mode)
            changed.append(path)
        run("/usr/bin/systemctl", "daemon-reload")
    except (OSError, ValueError, subprocess.TimeoutExpired, KeyboardInterrupt) as error:
        rollback_errors = []
        for path in reversed(changed):
            data, mode = previous[path]
            try:
                write_file(path, data, mode)
            except OSError as rollback_error:
                rollback_errors.append(str(rollback_error))
        try:
            run("/usr/bin/systemctl", "daemon-reload")
        except (OSError, ValueError, subprocess.TimeoutExpired) as rollback_error:
            rollback_errors.append(str(rollback_error))
        if rollback_errors:
            raise ValueError(f"{error}\nNie przywrócono w pełni poprzedniego stanu: "
                             + "; ".join(rollback_errors)) from error
        raise


def apply(version):
    if os.geteuid() != 0:
        raise ValueError("Potwierdź aktualizację usług jako administrator.")
    wanted = version_key(version)
    root_file(VERSION)
    if wanted <= version_key(VERSION.read_text(encoding="ascii").strip()):
        raise ValueError("Usługi są już w tej lub nowszej wersji.")
    with TemporaryDirectory(prefix="lunalith-release-", dir="/run") as tmp:
        staging = Path(tmp)
        bundle = staging / f"arch-update-monitor-system-{version}.zip"
        signature = bundle.with_suffix(".zip.sig")
        url = f"{RELEASES}/v{version}/{bundle.name}"
        download(url, bundle, MAX_ZIP)
        download(url + ".sig", signature, 8192)
        verify_signature(bundle, signature)
        contents = read_bundle(bundle, version)

        fd = os.open(LOCK, os.O_CREAT | os.O_RDWR | os.O_NOFOLLOW, 0o600)
        with os.fdopen(fd, "r+") as lock:
            try:
                fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
            except BlockingIOError:
                raise ValueError("Trwa inny przebieg aktualizacji systemu.") from None
            ensure_idle()
            if wanted <= version_key(VERSION.read_text(encoding="ascii").strip()):
                raise ValueError("Usługi są już w tej lub nowszej wersji.")
            install_files(contents, version, staging)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description="Aktualizacja podpisanego pakietu usług Lunalith.")
    parser.add_argument("version")
    args = parser.parse_args()
    try:
        apply(args.version)
    except (OSError, ValueError, BadZipFile, subprocess.TimeoutExpired, KeyboardInterrupt) as error:
        sys.exit(f"Aktualizacja usług: {error or 'przerwano'}")
