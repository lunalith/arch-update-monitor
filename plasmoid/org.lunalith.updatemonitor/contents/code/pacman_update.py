import os
import re
import subprocess
import sys


INHIBIT = ("/usr/bin/systemd-inhibit", "--what=shutdown", "--mode=block",
           "--no-ask-password", "--who=Aktualizacje systemu")
PACMAN = (*INHIBIT, "--why=Trwa aktualizacja pacmana i wykonywanie hooków.",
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
        print("Pacman zgłosił błąd mimo zakończenia transakcji. Sprawdź log, "
              "w tym wynik budowania initramfs, przed restartem.", file=sys.stderr)
        return PACMAN_ERROR
    return code


if __name__ == "__main__":
    result = run_pacman((*PACMAN, "-Syu", "--noconfirm", "--needed"))
    sys.exit(result if result >= 0 else 128 - result)
