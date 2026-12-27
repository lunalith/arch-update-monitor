#!/usr/bin/python3
import argparse
from concurrent.futures import ThreadPoolExecutor
from configparser import ConfigParser, Error as ConfigError
import fcntl
import json
import os
from pathlib import Path
import re
import shutil
import stat
import subprocess
import sys
from tempfile import TemporaryDirectory
import time

from pacman_update import INHIBIT, PACMAN, _, run_pacman


UNIT = "arch-auto-update.service"
PANEL_UNIT = "arch-update-panel.service"
STATE = Path("/var/lib/arch-auto-update/state.json")
PACMAN_LOG = STATE.with_name("panel-pacman.log")
ACTIVE_STATES = {"activating", "active", "deactivating", "reloading"}
FLATPAK_SCOPES = {"flatpak_system": "--system", "flatpak_user": "--user"}
APPLICATIONS = Path("/usr/share/applications")
ICON_NAME = re.compile(r"[A-Za-z0-9_][A-Za-z0-9._-]*")
ARCH_PACKAGE = re.compile(r"[a-zA-Z0-9@._+][a-zA-Z0-9@._+-]*")
FLATPAK_REF = re.compile(r"(?:app|runtime)/[\w.-]+/[\w-]+/[\w.-]+", re.ASCII)
UPDATE_TITLES = {
    "all": _("All sources"),
    "official": _("Official repositories"),
    "aur": _("AUR after a full repository upgrade"),
    "flatpak": "Flatpak",
    "flatpak_system": _("Flatpak · system installation"),
    "flatpak_user": _("Flatpak · user installation"),
}
ENV = {**os.environ, "LC_ALL": "C"}


class Console:
    @staticmethod
    def styled(text, color, stream):
        if stream.isatty() and os.environ.get("TERM", "dumb") not in {"", "dumb"} and "NO_COLOR" not in os.environ:
            return f"\033[{color}m{text}\033[0m"
        return text

    def heading(self, title):
        brand = self.styled(_("Lunalith | System Updates"), "1;36", sys.stdout)
        print(f"\n{brand}\n  {title}", flush=True)

    def step(self, index, total, title):
        marker = self.styled(f"[{index:02d}/{total:02d}]", "36", sys.stdout)
        print(f"\n{marker} {title}", flush=True)

    def note(self, message):
        print(f"  {message}", flush=True)

    def status(self, label, message, *, error=False):
        stream = sys.stderr if error else sys.stdout
        marker = self.styled(f"[{label}]", "31" if error else "32", stream)
        print(f"  {marker} {message}", file=stream, flush=True)


def command(*args, timeout=5, env=ENV):
    return subprocess.run(
        args, stdin=subprocess.DEVNULL, capture_output=True, text=True,
        encoding="utf-8", errors="replace", timeout=timeout, env=env, check=False,
    )


def output(result, accepted=(0,)):
    if result.returncode not in accepted:
        detail = result.stderr.strip() or result.stdout.strip()
        raise ValueError(detail[-400:] or _("Exit code: {code}").format(code=result.returncode))
    return result.stdout


def package_rows(text):
    rows = []
    for line in text.splitlines():
        if not line.strip():
            continue
        match = re.fullmatch(r"(\S+) +(\S+) +-> +(\S+)(?: +\[(?:ignored)\])?", line.strip())
        if not match:
            raise ValueError(_("Unexpected output: {line}").format(line=line[:160]))
        if not line.rstrip().endswith(" [ignored]"):
            rows.append({"name": match[1], "detail": f"{match[2]} → {match[3]}"})
    return rows


def desktop_icon(path):
    entry = ConfigParser(interpolation=None, delimiters=("=",), strict=False)
    entry.optionxform = str
    try:
        entry.read(path, encoding="utf-8")
        desktop = entry["Desktop Entry"]
        if desktop.get("Type") != "Application" or any(
            desktop.get(key) == "true" for key in ("Hidden", "NoDisplay")
        ):
            return None
        icon = desktop.get("Icon", "")
        if ICON_NAME.fullmatch(icon):
            return icon
        image = Path(icon)
        if image.is_absolute() and image.suffix.lower() in {".png", ".svg", ".xpm"} and image.is_file():
            return image.as_uri()
    except (ConfigError, KeyError, OSError, UnicodeError, ValueError):
        pass
    return None


def add_pacman_icons(rows):
    names = sorted({row["name"] for row in rows})
    if not names:
        return
    try:
        result = command("pacman", "-Ql", "--", *names, timeout=3)
    except (OSError, subprocess.TimeoutExpired):
        return

    candidates = {}
    for line in result.stdout.splitlines():
        name, _, filename = line.partition(" ")
        if filename.startswith(f"{APPLICATIONS}/") and filename.endswith(".desktop"):
            candidates.setdefault(name, []).append(Path(filename))
    icons = {}
    for name, paths in candidates.items():
        paths.sort(key=lambda path: (path.stem.rsplit(".", 1)[-1].casefold() != name.casefold(), path))
        for path in paths:
            if icon := desktop_icon(path):
                icons[name] = icon
                break
    for row in rows:
        if icon := icons.get(row["name"]):
            row["icon"] = icon


def flatpak_icon(scope, name):
    if not ICON_NAME.fullmatch(name):
        return None
    if scope == "--user":
        data_home = Path(os.environ.get("XDG_DATA_HOME") or Path.home() / ".local/share")
        base = Path(os.environ.get("FLATPAK_USER_DIR") or data_home / "flatpak")
    else:
        base = Path(os.environ.get("FLATPAK_SYSTEM_DIR") or "/var/lib/flatpak")
    return desktop_icon(base / "exports/share/applications" / f"{name}.desktop") or name


def official():
    with TemporaryDirectory(prefix="arch-update-check-") as db:
        result = command("checkupdates", "--nocolor", timeout=65,
                         env={**ENV, "CHECKUPDATES_DB": db})
    return package_rows(output(result, (0, 2)))


def aur():
    result = command("paru", "-Qua", "--color", "never", timeout=55)
    if result.returncode == 1 and not result.stdout.strip() and not result.stderr.strip():
        return []
    return package_rows(output(result))


def flatpak(scope):
    text = output(command("flatpak", "remote-ls", scope, "--updates",
                          "--columns=ref,version,origin", timeout=45))
    rows = []
    for line in text.splitlines():
        if not line.strip():
            continue
        fields = line.split("\t")
        if len(fields) != 3 or len(fields[0].split("/")) != 4:
            raise ValueError(_("Unexpected Flatpak output: {line}").format(line=line[:160]))
        ref, version, origin = fields
        kind, name, _, branch = ref.split("/")
        row = {"name": name, "detail": " · ".join(filter(None, (version, origin, branch))), "target": ref}
        if kind == "app" and (icon := flatpak_icon(scope, name)):
            row["icon"] = icon
        rows.append(row)
    return rows


def check_source(binary, query, optional=False):
    if not shutil.which(binary):
        if optional:
            return {"state": "disabled", "items": []}
        return {"state": "error", "message": _("Command not found: {binary}.").format(binary=binary)}
    try:
        return {"state": "ok", "items": query(), "checked": int(time.time())}
    except subprocess.TimeoutExpired:
        return {"state": "error", "message": _("Timed out waiting for {binary}.").format(binary=binary)}
    except (OSError, ValueError) as error:
        return {"state": "error", "message": str(error)}


def check():
    with ThreadPoolExecutor(max_workers=4) as pool:
        jobs = {
            "official": pool.submit(check_source, "checkupdates", official),
            "aur": pool.submit(check_source, "paru", aur, optional=True),
            "flatpak_system": pool.submit(check_source, "flatpak", lambda: flatpak("--system"), optional=True),
            "flatpak_user": pool.submit(check_source, "flatpak", lambda: flatpak("--user"), optional=True),
        }
        sources = {name: job.result() for name, job in jobs.items()}
    add_pacman_icons([row for source in ("official", "aur") for row in sources[source].get("items", ())])
    return {"sources": sources}


def unit_properties(unit, *keys):
    result = command("systemctl", "show", "--timestamp=unix", unit,
                     *(f"--property={key}" for key in keys))
    properties = dict(line.split("=", 1) for line in result.stdout.splitlines() if "=" in line)
    if properties.get("LoadState") == "not-found":
        return properties
    output(result)
    if not set(keys).issubset(properties):
        raise ValueError(_("No systemd properties for {unit}.").format(unit=unit))
    return properties


def timestamp(properties, key):
    value = properties.get(key, "").removeprefix("@")
    return int(value) if value.isascii() and value.isdigit() else 0


def read_state(errors):
    try:
        state = json.loads(STATE.read_text(encoding="utf-8"))
        if (not isinstance(state, dict) or type(state.get("started")) is not int
                or type(state.get("finished")) is not int
                or not isinstance(state.get("phase"), str)
                or state.get("state") not in {"running", "success", "warning", "failed"}):
            raise ValueError(_("invalid format"))
        return state
    except FileNotFoundError:
        return {}
    except (OSError, ValueError) as error:
        errors.append(_("Saved update status: {error}").format(error=error))
        return {}


def manual_lock():
    path = Path(os.environ["XDG_RUNTIME_DIR"]) / "arch-update-manual.lock"
    fd = os.open(path, os.O_CREAT | os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK, 0o600)
    try:
        info = os.fstat(fd)
        if not stat.S_ISREG(info.st_mode) or info.st_uid != os.getuid() or info.st_nlink != 1:
            raise OSError(_("Invalid lock file in the session directory."))
        return os.fdopen(fd, "rb")
    except BaseException:
        os.close(fd)
        raise


def manual_running():
    if "XDG_RUNTIME_DIR" not in os.environ:
        return False
    with manual_lock() as lock:
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            return True
        return False


def tail(path):
    with path.open("rb") as stream:
        stream.seek(0, os.SEEK_END)
        size = stream.tell()
        stream.seek(max(0, size - 12000))
        text = stream.read(12000).decode("utf-8", "replace")
    return text.replace("\r\n", "\n").replace("\r", "\n")


def panel_status(errors, locked, unit):
    supported = os.access(PACMAN_LOG, os.R_OK)
    if "XDG_RUNTIME_DIR" not in os.environ:
        return supported, {}
    runtime = Path(os.environ["XDG_RUNTIME_DIR"])
    try:
        state = json.loads((runtime / "arch-update-panel.json").read_text(encoding="utf-8"))
    except FileNotFoundError:
        return supported, {}
    except (OSError, ValueError) as error:
        errors.append(_("Update output: {error}").format(error=error))
        return supported, {}
    try:
        state["log"] = tail(runtime / "arch-update-panel.log")
        pacman_active = False
        if state["kind"] in {"official", "all"}:
            pacman_active = unit.get("ActiveState") in ACTIVE_STATES
            if supported and timestamp(unit, "ExecMainStartTimestamp") >= state["started"]:
                state["log"] = tail(PACMAN_LOG) + "\n" + state["log"]
        if state["state"] == "running" and not locked and not pacman_active:
            state["state"] = "failed"
            state["log"] += "\n" + _("Stopped following update output.")
    except (OSError, ValueError, TypeError, KeyError, subprocess.TimeoutExpired) as error:
        errors.append(_("Update output: {error}").format(error=error))
        return supported, {}
    return supported, state


def status():
    errors = []
    state = read_state(errors)
    installed = False
    active = automatic = False
    start = end = next_run = 0
    result = ""
    skipped = False
    try:
        service = unit_properties(UNIT, "LoadState", "ActiveState", "Result", "StateDirectory",
                                  "ExecMainStartTimestamp", "ExecMainExitTimestamp", "ExecMainStatus")
        installed = service["LoadState"] == "loaded" and service["StateDirectory"] == "arch-auto-update"
        active = service.get("ActiveState") in ACTIVE_STATES
        start = timestamp(service, "ExecMainStartTimestamp")
        end = timestamp(service, "ExecMainExitTimestamp")
        result = service.get("Result", "")
        skipped = result == "success" and service.get("ExecMainStatus") == "75"
        timer = unit_properties("arch-auto-update.timer", "LoadState", "UnitFileState",
                                "ActiveState", "NextElapseUSecRealtime")
        automatic = timer.get("UnitFileState") in {"enabled", "enabled-runtime"} or timer.get("ActiveState") == "active"
        if timer.get("ActiveState") == "active":
            next_run = timestamp(timer, "NextElapseUSecRealtime")
    except (OSError, ValueError, subprocess.TimeoutExpired) as error:
        errors.append(f"Systemd: {error}")

    phase = ""
    last = {}
    if active:
        phase = state["phase"] if state.get("state") == "running" and state["started"] >= start else "starting"
    elif state and (skipped or not start or state["started"] >= start) and state["state"] != "running":
        if result in {"", "success", "exit-code"} or state["state"] == "failed":
            last = state
    if not active and not skipped and not last and (end or state.get("state") == "running") and not errors:
        if result not in {"", "success"} or state.get("state") == "running":
            message = (_("The update did not complete ({result}).").format(result=result)
                       if result else _("The update was interrupted."))
            last = {"state": "failed", "finished": end, "message": message}
        else:
            last = {"state": "success", "finished": end, "message": ""}

    locked = False
    try:
        locked = manual_running()
    except OSError as error:
        errors.append(_("Manual update status: {error}").format(error=error))
    panel_unit = {}
    try:
        panel_unit = unit_properties(PANEL_UNIT, "LoadState", "ActiveState", "ExecMainStartTimestamp")
    except (OSError, ValueError, subprocess.TimeoutExpired) as error:
        errors.append(_("Panel service: {error}").format(error=error))
    panel_supported, panel = panel_status(errors, locked and not active, panel_unit)
    pacman_lock = False
    if not active:
        try:
            if panel_unit.get("ActiveState") in ACTIVE_STATES or panel.get("state") == "running":
                phase = "panel"
            elif locked:
                phase = "manual"
            else:
                db = Path(output(command("pacman-conf", "DBPath")).strip())
                if not db.is_absolute():
                    raise ValueError(_("Invalid pacman database path."))
                if (db / "db.lck").exists():
                    result = command("pgrep", "-x", "pacman")
                    output(result, accepted=(0, 1))
                    if result.returncode == 0:
                        phase = "transaction"
                    else:
                        pacman_lock = True
                elif command("pgrep", "-u", str(os.getuid()), "-x", "makepkg").returncode == 0:
                    phase = "build"
        except (OSError, ValueError, subprocess.TimeoutExpired) as error:
            errors.append(_("Pacman status: {error}").format(error=error))

    reboot = (not phase and not pacman_lock and not errors
              and not (Path("/usr/lib/modules") / os.uname().release).is_dir())
    return {"installed": installed, "automatic": automatic, "active": active, "phase": phase, "started": start,
            "last": last, "next": next_run, "errors": errors,
            "panel_supported": panel_supported, "panel": panel,
            "pacman_lock": pacman_lock, "reboot": reboot}


def validate_target(kind, target):
    if (kind == "aur" and target and not ARCH_PACKAGE.fullmatch(target)
            or kind in FLATPAK_SCOPES and target and not FLATPAK_REF.fullmatch(target)
            or kind in {"official", "all", "flatpak"} and target):
        raise ValueError(_("Invalid package identifier."))


def package_details(kind, target):
    if kind in {"official", "aur"} and ARCH_PACKAGE.fullmatch(target):
        args = ("pacman", "-Qi", "--", target)
    elif kind in FLATPAK_SCOPES and FLATPAK_REF.fullmatch(target):
        args = ("flatpak", "info", FLATPAK_SCOPES[kind], "--", target)
    else:
        raise ValueError(_("Invalid package identifier."))
    return {"text": output(command(*args)).strip()}


def flatpak_scopes_for(kind):
    if kind in FLATPAK_SCOPES:
        return ((kind, FLATPAK_SCOPES[kind]),)
    if kind == "flatpak" or (kind == "all" and shutil.which("flatpak")):
        return FLATPAK_SCOPES.items()
    return ()


def require_idle_services():
    for unit in (UNIT, PANEL_UNIT):
        if unit_properties(unit, "LoadState", "ActiveState").get("ActiveState") in ACTIVE_STATES:
            raise ValueError(_("An update service is already running. Wait for it to finish."))


def lock_manual(lock):
    try:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except BlockingIOError:
        raise ValueError(_("Another update is already running.")) from None


def update(kind, target, console):
    validate_target(kind, target)
    if target:
        console.note(_("Package: {target}").format(target=target))
    console.note(_("Interactive mode · messages and prompts come from the package managers."))
    if "XDG_RUNTIME_DIR" not in os.environ:
        raise ValueError(_("The XDG_RUNTIME_DIR session directory is missing."))

    updates_official = kind in {"all", "official", "aur"}
    with manual_lock() as lock:
        lock_manual(lock)
        require_idle_services()

        stages = []
        if updates_official:
            if not shutil.which("timeshift"):
                raise ValueError(_("Timeshift is not installed. Installation did not start."))
            stages.extend([
                (_("Timeshift snapshot"), ("/usr/bin/sudo", "/usr/bin/timeout", "300s", "/usr/bin/timeshift",
                                     "--create", "--scripted", "--tags", "D"),
                 _("No Timeshift snapshot was created. Installation did not start."), False),
                (_("Official repositories · pacman"), ("/usr/bin/sudo", *PACMAN, "-Syu"),
                 _("Could not verify that the pacman upgrade succeeded. Check the log before restarting."), True),
            ])

        if kind == "aur" or (kind == "all" and shutil.which("paru")):
            args = ("-Sa", "--review", "--confirm", "--", target) if target else ("-Sua", "--review", "--confirm")
            reason = _("An AUR update is running.")
            stages.append(("AUR · paru", (*INHIBIT, f"--why={reason}", "/usr/bin/paru", *args), "", False))
        elif kind == "all":
            console.note(_("Skipped AUR: paru is not installed."))
        scopes = flatpak_scopes_for(kind)
        if kind == "all" and not scopes:
            console.note(_("Skipped Flatpak: it is not installed."))
        for source, scope in scopes:
            args = ("/usr/bin/flatpak", "update", scope, *(("--", target) if target else ()))
            stages.append((UPDATE_TITLES[source], args, "", False))

        failed = []
        for index, (title, args, stop_message, check_pacman) in enumerate(stages, start=1):
            console.step(index, len(stages), title)
            try:
                code = run_pacman(args) if check_pacman else subprocess.run(args, check=False).returncode
                if code == 0:
                    console.status("OK", _("Stage completed."))
                    continue
                detail = _("The command exited with code {code}.").format(code=code)
            except OSError as error:
                detail = str(error)
            console.status(_("ERROR"), detail, error=True)
            if stop_message:
                raise ValueError(stop_message)
            failed.append(title)

        print(flush=True)
        if failed:
            raise ValueError(_("Stages completed: {done}/{total}. Not completed: {failed}.").format(
                done=len(stages) - len(failed), total=len(stages), failed=", ".join(failed)))
        console.status("OK", _("Update finished. Stages completed: {done}/{total}.").format(
            done=len(stages), total=len(stages)))
        if updates_official:
            console.note(_("To review configuration files, run: sudo pacdiff"))


def show_journal(console):
    console.heading(_("Scheduled update journal"))
    console.note(_("Last 200 entries for {unit}.").format(unit=UNIT))
    print(flush=True)
    result = subprocess.run(("/usr/bin/journalctl", "-u", UNIT, "-n", "200", "--no-pager"), check=False)
    if result.returncode:
        raise ValueError(_("Could not read the journal (exit code {code}).").format(code=result.returncode))


def panel_update(kind, target):
    validate_target(kind, target)
    if "XDG_RUNTIME_DIR" not in os.environ:
        sys.exit(_("The XDG_RUNTIME_DIR session directory is missing."))
    runtime = Path(os.environ["XDG_RUNTIME_DIR"])
    state_path = runtime / "arch-update-panel.json"
    started = int(time.time())

    def save(state):
        tmp = state_path.with_suffix(".tmp")
        with os.fdopen(os.open(tmp, os.O_CREAT | os.O_TRUNC | os.O_WRONLY | os.O_NOFOLLOW, 0o600), "w") as stream:
            json.dump({"state": state, "kind": kind, "target": target, "started": started}, stream)
        tmp.replace(state_path)

    with manual_lock() as lock:
        lock_manual(lock)
        require_idle_services()
        with os.fdopen(os.open(runtime / "arch-update-panel.log",
                              os.O_CREAT | os.O_TRUNC | os.O_WRONLY | os.O_NOFOLLOW, 0o600), "w",
                       encoding="utf-8", buffering=1) as log:
            save("running")
            print(f"Lunalith | {UPDATE_TITLES[kind]}", file=log)
            if target:
                print("  " + _("Package: {target}").format(target=target), file=log)

            def log_error(message):
                print(f"  [{_('ERROR')}] {message}", file=log)

            def run(title, *args):
                print(f"\n[{_('STAGE')}] {title}", file=log)
                try:
                    code = subprocess.run(args, stdin=subprocess.DEVNULL, stdout=log,
                                          stderr=subprocess.STDOUT, check=False).returncode
                    if code == 0:
                        print("  [OK] " + _("Stage completed."), file=log)
                    return code
                except OSError as error:
                    log_error(str(error))
                    return 1

            failed = False
            try:
                if kind in {"official", "all"}:
                    if not os.access(PACMAN_LOG, os.R_OK):
                        log_error(_("Install the system package or use Konsole."))
                        failed = True
                    else:
                        code = run(_("Pacman — approve the KDE authorization dialog"),
                                   "/usr/bin/pkexec", "--disable-internal-agent", "/usr/bin/systemctl",
                                   "start", PANEL_UNIT)
                        if code:
                            detail = (_("The operation was not authorized or access was denied.")
                                      if code in {126, 127} else _("Pacman did not complete (exit code {code}).").format(code=code))
                            log_error(detail)
                            failed = True
                if not failed:
                    for source, scope in flatpak_scopes_for(kind):
                        code = run(UPDATE_TITLES[source], "/usr/bin/flatpak", "update", scope, "-y",
                                   *(("--", target) if target else ()))
                        if code:
                            log_error(_("Flatpak did not complete (exit code {code}). You can use Konsole.").format(code=code))
                            failed = True
            finally:
                save("failed" if failed or sys.exc_info()[0] else "success")
    return int(failed)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=_("Lunalith | Arch Linux System Updates"))
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--status", action="store_true")
    mode.add_argument("--check", action="store_true")
    mode.add_argument("--update", choices=("all", "official", "aur", "flatpak", *FLATPAK_SCOPES))
    mode.add_argument("--panel-update", choices=("all", "official", "flatpak", *FLATPAK_SCOPES))
    mode.add_argument("--details", choices=("official", "aur", *FLATPAK_SCOPES))
    mode.add_argument("--journal", action="store_true", help=_("Show the scheduled update journal."))
    parser.add_argument("target", nargs="?", default="")
    args = parser.parse_args()
    if args.target and not (args.update or args.panel_update or args.details):
        parser.error(_("A target requires --update, --panel-update or --details."))
    if args.update or args.journal:
        console = Console()
        try:
            if args.journal:
                show_journal(console)
            else:
                console.heading(_("Manual update · {source}").format(source=UPDATE_TITLES[args.update]))
                update(args.update, args.target, console)
        except (OSError, ValueError, subprocess.TimeoutExpired) as error:
            console.status(_("ERROR"), str(error), error=True)
            sys.exit(1)
        except KeyboardInterrupt:
            console.status(_("INTERRUPTED"), _("Update stopped."), error=True)
            sys.exit(1)
    elif args.panel_update:
        try:
            sys.exit(panel_update(args.panel_update, args.target))
        except (OSError, ValueError, subprocess.TimeoutExpired) as error:
            sys.exit(_("Could not start the update: {error}").format(error=error))
        except KeyboardInterrupt:
            sys.exit(_("The manual update was interrupted."))
    elif args.details:
        try:
            print(json.dumps(package_details(args.details, args.target), ensure_ascii=False))
        except (OSError, ValueError, subprocess.TimeoutExpired) as error:
            sys.exit(str(error))
    else:
        print(json.dumps(status() if args.status else check(), ensure_ascii=False))
