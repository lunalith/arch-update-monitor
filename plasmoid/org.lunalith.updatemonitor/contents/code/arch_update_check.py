#!/usr/bin/python3
import argparse
from concurrent.futures import ThreadPoolExecutor
import fcntl
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
from tempfile import TemporaryDirectory
import time


UNIT = "arch-auto-update.service"
PANEL_UNIT = "arch-update-panel.service"
STATE = Path("/var/lib/arch-auto-update/state.json")
PACMAN_LOG = STATE.with_name("panel-pacman.log")
FLATPAK_SCOPES = {"flatpak_system": "--system", "flatpak_user": "--user"}
ENV = {**os.environ, "LC_ALL": "C"}


def command(*args, timeout=5, env=ENV):
    return subprocess.run(
        args, stdin=subprocess.DEVNULL, capture_output=True, text=True,
        encoding="utf-8", errors="replace", timeout=timeout, env=env, check=False,
    )


def output(result, accepted=(0,)):
    if result.returncode not in accepted:
        detail = result.stderr.strip() or result.stdout.strip()
        raise ValueError(detail[-400:] or f"Kod wyjścia: {result.returncode}")
    return result.stdout


def package_rows(text):
    rows = []
    for line in text.splitlines():
        if not line.strip():
            continue
        match = re.fullmatch(r"(\S+) +(\S+) +-> +(\S+)(?: +\[(?:ignored)\])?", line.strip())
        if not match:
            raise ValueError(f"Nierozpoznany wynik: {line[:160]}")
        if not line.rstrip().endswith(" [ignored]"):
            rows.append({"name": match[1], "detail": f"{match[2]} → {match[3]}"})
    return rows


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
            raise ValueError(f"Nierozpoznany wynik Flatpak: {line[:160]}")
        ref, version, origin = fields
        _, name, _, branch = ref.split("/")
        rows.append({"name": name,
                     "detail": " · ".join(filter(None, (version, origin, branch))),
                     "target": ref})
    return rows


def check_source(binary, query, optional=False):
    if not shutil.which(binary):
        if optional:
            return {"state": "disabled", "items": []}
        return {"state": "error", "message": f"Brak polecenia {binary}."}
    try:
        return {"state": "ok", "items": query(), "checked": int(time.time())}
    except subprocess.TimeoutExpired:
        return {"state": "error", "message": f"Przekroczono czas oczekiwania: {binary}."}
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
        return {"sources": {name: job.result() for name, job in jobs.items()}}


def unit_properties(unit, *keys):
    result = command("systemctl", "show", "--timestamp=unix", unit,
                     *(f"--property={key}" for key in keys))
    properties = dict(line.split("=", 1) for line in result.stdout.splitlines() if "=" in line)
    if properties.get("LoadState") == "not-found":
        return properties
    output(result)
    if not set(keys).issubset(properties):
        raise ValueError(f"Brak właściwości systemd dla {unit}.")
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
            raise ValueError("nieprawidłowy format")
        return state
    except FileNotFoundError:
        return {}
    except (OSError, ValueError) as error:
        errors.append(f"Zapis przebiegu: {error}")
        return {}


def manual_lock():
    return (Path(os.environ["XDG_RUNTIME_DIR"]) / "arch-update-manual.lock").open("a")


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


def panel_status(errors, locked):
    supported = os.access(PACMAN_LOG, os.R_OK)
    if "XDG_RUNTIME_DIR" not in os.environ:
        return supported, {}
    runtime = Path(os.environ["XDG_RUNTIME_DIR"])
    try:
        state = json.loads((runtime / "arch-update-panel.json").read_text(encoding="utf-8"))
    except FileNotFoundError:
        return supported, {}
    except (OSError, ValueError) as error:
        errors.append(f"Podgląd przebiegu: {error}")
        return supported, {}
    try:
        state["log"] = tail(runtime / "arch-update-panel.log")
        pacman_active = False
        if supported and state["kind"] in {"official", "all"}:
            unit = unit_properties(PANEL_UNIT, "LoadState", "ActiveState", "ExecMainStartTimestamp")
            pacman_active = unit.get("ActiveState") in {"activating", "active", "deactivating"}
            if timestamp(unit, "ExecMainStartTimestamp") >= state["started"]:
                state["log"] = tail(PACMAN_LOG) + "\n" + state["log"]
        if state["state"] == "running" and not locked and not pacman_active:
            state["state"] = "failed"
            state["log"] += "\nPrzerwano podgląd przebiegu."
    except (OSError, ValueError, TypeError, KeyError, subprocess.TimeoutExpired) as error:
        errors.append(f"Podgląd przebiegu: {error}")
        return supported, {}
    return supported, state


def status():
    errors = []
    state = read_state(errors)
    installed = False
    active = automatic = False
    start = end = next_run = 0
    result = ""
    try:
        service = unit_properties(UNIT, "LoadState", "ActiveState", "Result", "StateDirectory",
                                  "ExecMainStartTimestamp", "ExecMainExitTimestamp", "ExecMainStatus")
        installed = service["LoadState"] == "loaded" and service["StateDirectory"] == "arch-auto-update"
        active = service.get("ActiveState") in {"activating", "active", "deactivating", "reloading"}
        start = timestamp(service, "ExecMainStartTimestamp")
        end = timestamp(service, "ExecMainExitTimestamp")
        result = service.get("Result", "")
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
    elif state and (not start or state["started"] >= start) and state["state"] != "running":
        if result in {"", "success", "exit-code"} or state["state"] == "failed":
            last = state
    if not active and not last and (end or state.get("state") == "running") and not errors:
        if result not in {"", "success"} or state.get("state") == "running":
            last = {"state": "failed", "finished": end,
                    "message": f"Przebieg nie został ukończony ({result or 'przerwany'})."}
        elif service.get("ExecMainStatus") != "75":
            last = {"state": "success", "finished": end, "message": ""}

    locked = False
    try:
        locked = manual_running()
    except OSError as error:
        errors.append(f"Stan aktualizacji ręcznej: {error}")
    panel_supported, panel = panel_status(errors, locked)
    if not active:
        try:
            db = output(command("pacman-conf", "DBPath")).strip()
            if not Path(db).is_absolute():
                raise ValueError("Nieprawidłowa ścieżka bazy pacmana.")
            if locked or panel.get("state") == "running":
                phase = "manual"
            elif (Path(db) / "db.lck").exists():
                phase = "transaction"
            elif command("pgrep", "-u", str(os.getuid()), "-x", "makepkg").returncode == 0:
                phase = "build"
        except (OSError, ValueError, subprocess.TimeoutExpired) as error:
            errors.append(f"Stan pacmana: {error}")

    return {"installed": installed, "automatic": automatic, "active": active, "phase": phase, "started": start,
            "last": last, "next": next_run, "errors": errors,
            "panel_supported": panel_supported, "panel": panel,
            "reboot": not (Path("/usr/lib/modules") / os.uname().release).is_dir()}


def validate_target(kind, target):
    if (kind == "aur" and target and not re.fullmatch(r"[a-zA-Z0-9@._+][a-zA-Z0-9@._+-]*", target)
            or kind in FLATPAK_SCOPES and target and not re.fullmatch(r"(?:app|runtime)/[\w.-]+/[\w-]+/[\w.-]+", target, re.ASCII)
            or kind in {"official", "all", "flatpak"} and target):
        sys.exit("Nieprawidłowy identyfikator pakietu.")


def flatpak_scopes_for(kind):
    if kind in FLATPAK_SCOPES:
        return ((kind, FLATPAK_SCOPES[kind]),)
    if kind == "flatpak" or (kind == "all" and shutil.which("flatpak")):
        return FLATPAK_SCOPES.items()
    return ()


def check_no_automatic_update():
    if unit_properties(UNIT, "LoadState", "ActiveState").get("ActiveState") in {"activating", "active", "deactivating"}:
        sys.exit("Automatyczna aktualizacja już trwa. Poczekaj na jej zakończenie.")


def lock_manual(lock):
    try:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except BlockingIOError:
        sys.exit("Inna ręczna aktualizacja z panelu już trwa.")


def update(kind, target):
    validate_target(kind, target)
    if "XDG_RUNTIME_DIR" not in os.environ:
        sys.exit("Brak katalogu sesji XDG_RUNTIME_DIR.")
    with manual_lock() as lock:
        lock_manual(lock)
        check_no_automatic_update()

        def run(*args):
            print(f"\n==> {' '.join(args)}", flush=True)
            try:
                code = subprocess.run(args, check=False).returncode
            except OSError as error:
                print(error, file=sys.stderr)
                return 1
            if code:
                print(f"Polecenie zakończyło się kodem {code}.", file=sys.stderr)
            return code

        if kind in {"all", "official", "aur"}:
            print("Najpierw kopia Timeshift, następnie pełne uaktualnienie oficjalnych repozytoriów.", flush=True)
            if not shutil.which("timeshift"):
                sys.exit("Brak Timeshift; nie rozpoczęto instalacji.")
            if run("/usr/bin/sudo", "/usr/bin/timeout", "300s", "/usr/bin/timeshift", "--create", "--scripted",
                   "--tags", "D", "--comments", time.strftime("manual-update %F %T")):
                sys.exit("Nie utworzono kopii Timeshift; nie rozpoczęto instalacji.")
            if run("/usr/bin/sudo", "/usr/bin/pacman", "-Syu"):
                sys.exit("Nie ukończono pełnej aktualizacji pacmana; pominięto pozostałe etapy.")

        failed = []
        if kind == "aur" or (kind == "all" and shutil.which("paru")):
            args = ("-Sa", "--review", "--confirm", "--", target) if target else ("-Sua", "--review", "--confirm")
            if run("/usr/bin/paru", *args):
                failed.append("AUR")
        for source, scope in flatpak_scopes_for(kind):
            if run("/usr/bin/flatpak", "update", scope, *(("--", target) if target else ())):
                failed.append(source)
        if failed:
            sys.exit("Nie ukończono: " + ", ".join(failed))
        print("\nZakończono. Pliki konfiguracyjne możesz sprawdzić przez sudo pacdiff.")


def panel_update(kind, target):
    validate_target(kind, target)
    if "XDG_RUNTIME_DIR" not in os.environ:
        sys.exit("Brak katalogu sesji XDG_RUNTIME_DIR.")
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
        check_no_automatic_update()
        with os.fdopen(os.open(runtime / "arch-update-panel.log",
                              os.O_CREAT | os.O_TRUNC | os.O_WRONLY | os.O_NOFOLLOW, 0o600), "w",
                       encoding="utf-8", buffering=1) as log:
            save("running")

            def run(title, *args):
                print(f"\n==> {title}", file=log)
                try:
                    return subprocess.run(args, stdin=subprocess.DEVNULL, stdout=log,
                                          stderr=subprocess.STDOUT, check=False).returncode
                except OSError as error:
                    print(error, file=log)
                    return 1

            failed = False
            try:
                if kind in {"official", "all"}:
                    if not os.access(PACMAN_LOG, os.R_OK):
                        print("Zainstaluj część systemową lub użyj Konsole.", file=log)
                        failed = True
                    else:
                        code = run("Pacman — potwierdź w systemowym oknie KDE",
                                   "/usr/bin/pkexec", "--disable-internal-agent", "/usr/bin/systemctl",
                                   "start", PANEL_UNIT)
                        if code:
                            print("Nie potwierdzono operacji lub odmówiono dostępu."
                                  if code in {126, 127} else f"Pacman nie zakończył przebiegu (kod {code}).",
                                  file=log)
                            failed = True
                if not failed:
                    for _, scope in flatpak_scopes_for(kind):
                        code = run(f"Flatpak {scope}", "/usr/bin/flatpak", "update", scope, "-y",
                                   *(("--", target) if target else ()))
                        if code:
                            print(f"Flatpak nie ukończył przebiegu (kod {code}). Możesz użyć Konsole.", file=log)
                            failed = True
            finally:
                save("failed" if failed or sys.exc_info()[0] else "success")
    return int(failed)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description="Stan aktualizacji Arch Linux dla Plasma.")
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--status", action="store_true")
    mode.add_argument("--check", action="store_true")
    mode.add_argument("--update", choices=("all", "official", "aur", "flatpak", *FLATPAK_SCOPES))
    mode.add_argument("--panel-update", choices=("all", "official", "flatpak", *FLATPAK_SCOPES))
    parser.add_argument("target", nargs="?", default="")
    args = parser.parse_args()
    if args.update or args.panel_update:
        try:
            if args.panel_update:
                sys.exit(panel_update(args.panel_update, args.target))
            update(args.update, args.target)
        except (OSError, ValueError, subprocess.TimeoutExpired) as error:
            sys.exit(f"Nie można uruchomić aktualizacji: {error}")
        except KeyboardInterrupt:
            sys.exit("Przerwano ręczną aktualizację.")
    elif args.target:
        parser.error("Cel wymaga --update.")
    else:
        print(json.dumps(status() if args.status else check(), ensure_ascii=False))
