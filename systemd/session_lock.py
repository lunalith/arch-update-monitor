import fcntl
import os
import stat
import subprocess
import sys
from contextlib import contextmanager


LOCK_NAME = "arch-update-manual.lock"


@contextmanager
def lock_file(runtime, uid):
    try:
        directory = os.open(runtime, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW)
    except FileNotFoundError:
        # The timer also runs when the configured user has no graphical session.
        yield None
        return
    try:
        if os.fstat(directory).st_uid != uid:
            raise ValueError("Katalog sesji nie należy do skonfigurowanego użytkownika.")
        try:
            lock = os.open(LOCK_NAME, os.O_CREAT | os.O_EXCL | os.O_WRONLY | os.O_NOFOLLOW,
                           0o600, dir_fd=directory)
        except FileExistsError:
            entry = os.open(LOCK_NAME, os.O_PATH | os.O_NOFOLLOW, dir_fd=directory)
            try:
                info = os.fstat(entry)
                if not stat.S_ISREG(info.st_mode) or info.st_uid != uid or info.st_nlink != 1:
                    raise ValueError("Nieprawidłowy plik blokady w katalogu sesji.")
                lock = os.open(f"/proc/self/fd/{entry}", os.O_RDONLY)
            finally:
                os.close(entry)
        else:
            try:
                os.fchown(lock, uid, -1)
            except OSError:
                os.close(lock)
                raise
        try:
            yield lock
        finally:
            os.close(lock)
    finally:
        os.close(directory)


def run(uid, cmd):
    with lock_file(f"/run/user/{uid}", uid) as lock:
        if lock is not None:
            try:
                fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
            except BlockingIOError:
                print("Pominięto harmonogram: trwa ręczna aktualizacja.", file=sys.stderr)
                return 75
        code = subprocess.run(cmd, check=False).returncode
        return code if code >= 0 else 128 - code


if __name__ == "__main__":
    try:
        uid = os.environ.get("UPDATE_UID", "")
        if not (uid.isascii() and uid.isdecimal() and uid[0] != "0"):
            raise ValueError("Ustaw UPDATE_UID w /etc/arch-auto-update.conf przed włączeniem harmonogramu.")
        result = run(int(uid), sys.argv[1:])
    except (KeyError, OSError, ValueError) as error:
        sys.exit(f"Blokada aktualizacji: {error}")
    sys.exit(result)
