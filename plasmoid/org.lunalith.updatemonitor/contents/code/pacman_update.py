import gettext
import os
from pathlib import Path
import re
import subprocess
import sys


def widget_gettext():
    contents = Path(__file__).resolve().parent.parent
    if contents.name != "contents":
        return gettext.NullTranslations().gettext

    override = os.environ.get("ARCH_UPDATE_MONITOR_LANGUAGE", "")
    if re.fullmatch(r"[a-z]{2,3}(?:_[A-Z]{2})?", override):
        preferences = [override]
    else:
        preferences = os.environ.get("LANGUAGE", "").split(":")
        preferences.extend(os.environ.get(key, "") for key in ("LC_ALL", "LC_MESSAGES", "LANG"))
    languages = []
    for preference in filter(None, preferences):
        # Do not skip the built-in English strings in favor of a lower-priority catalog.
        base = re.split(r"[_.@]", preference, maxsplit=1)[0]
        if base in {"en", "C", "POSIX"}:
            break
        languages.append(preference)
    return gettext.translation(f"plasma_applet_{contents.parent.name}", contents / "locale",
                               languages=languages, fallback=True).gettext


_ = widget_gettext()

INHIBIT = ("/usr/bin/systemd-inhibit", "--what=shutdown", "--mode=block",
           "--no-ask-password", "--who=" + _("System Updates"))
PACMAN = (*INHIBIT, "--why=" + _("A pacman upgrade and its hooks are running."),
          "/usr/bin/env", "LC_ALL=C", "/usr/bin/pacman")
ANSI_COLOR = re.compile(rb"\x1b\[[0-9;]*m")
PACMAN_ERROR = 65


def has_error(output):
    return any(ANSI_COLOR.sub(b"", line).lstrip().startswith(b"error:")
               for line in output.splitlines())


def run_pacman(args):
    reported_error = False
    pending = b""
    # libalpm logs failed post-transaction hooks to stderr without failing the transaction.
    with subprocess.Popen(args, stderr=subprocess.PIPE) as process:
        while chunk := os.read(process.stderr.fileno(), 4096):
            sys.stderr.buffer.write(chunk)
            sys.stderr.buffer.flush()
            lines, newline, pending = (pending + chunk).rpartition(b"\n")
            if newline:
                reported_error |= has_error(lines)
        code = process.wait()
    if code == 0 and (reported_error or has_error(pending)):
        print(_("Pacman reported an error despite completing the transaction. Check the log, "
                "including the initramfs build, before restarting."), file=sys.stderr)
        return PACMAN_ERROR
    return code


if __name__ == "__main__":
    result = run_pacman((*PACMAN, "-Syu", "--noconfirm", "--needed"))
    sys.exit(result if result >= 0 else 128 - result)
