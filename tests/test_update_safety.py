import gettext
import io
import json
import os
from pathlib import Path
import selectors
import subprocess
import sys
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import Mock, patch
from zipfile import ZipFile

import build_zip


ROOT = Path(__file__).resolve().parents[1]
CODE = ROOT / "plasmoid/org.lunalith.updatemonitor/contents/code"
sys.path[:0] = [str(CODE), str(ROOT / "systemd")]

import arch_update_check
import session_lock


class PacmanTests(unittest.TestCase):
    def wrapper(self, command):
        script = ("import sys; from pacman_update import run_pacman; "
                  "sys.exit(run_pacman(sys.argv[1:]))")
        return [sys.executable, "-c", script, sys.executable, "-c", command]

    def test_hook_error_overrides_transaction_success_but_warning_does_not(self):
        for output, code, expected in [
            (b"\x1b[31merror:\x1b[0m command failed to execute correctly", 0, 65),
            (b"warning: check configuration file\n", 0, 0),
            (b"error: transaction failed\n", 4, 4),
        ]:
            with self.subTest(output=output, code=code):
                result = subprocess.run(
                    self.wrapper(f"import os, sys; os.write(2, {output!r}); sys.exit({code})"),
                    cwd=CODE, capture_output=True, timeout=5,
                )
                self.assertEqual(result.returncode, expected, result.stderr)
                self.assertIn(output, result.stderr)

    def test_prompts_without_a_newline_are_visible_before_input(self):
        command = "import os; os.write(2, b'Continue? '); input()"
        with subprocess.Popen(self.wrapper(command), cwd=CODE, stdin=subprocess.PIPE,
                              stderr=subprocess.PIPE) as process:
            try:
                with selectors.DefaultSelector() as ready:
                    ready.register(process.stderr, selectors.EVENT_READ)
                    self.assertTrue(ready.select(5), "Prompt was not forwarded before input")
                    self.assertEqual(os.read(process.stderr.fileno(), 10), b"Continue? ")
                _, errors = process.communicate(b"y\n", timeout=5)
                self.assertEqual(process.returncode, 0, errors)
            finally:
                if process.poll() is None:
                    process.stdin.close()
                    process.wait(timeout=5)

    def test_official_hook_failure_stops_before_aur(self):
        with TemporaryDirectory() as directory, patch.dict(os.environ, XDG_RUNTIME_DIR=directory):
            with (patch.object(arch_update_check, "require_idle_services"),
                  patch.object(arch_update_check.shutil, "which", return_value="/usr/bin/timeshift"),
                  patch.object(arch_update_check.subprocess, "run", return_value=Mock(returncode=0)) as stage,
                  patch.object(arch_update_check, "run_pacman", return_value=65)):
                with self.assertRaisesRegex(ValueError, "before restarting"):
                    arch_update_check.update("aur", "", Mock())
                self.assertEqual(stage.call_count, 1)


class PackageIconTests(unittest.TestCase):
    def test_arch_updates_use_the_main_launcher_and_keep_packages_without_icons(self):
        with TemporaryDirectory() as directory:
            applications = Path(directory)
            launchers = {
                "aaa-settings.desktop": "Type=Application\nNoDisplay=true\nIcon=settings",
                "editor-helper.desktop": "Type=Application\nIcon=helper",
                "org.example.editor.desktop": "Type=Application\nIcon=editor-app\n[Desktop Action New]\nIcon=action-icon",
                "invalid.desktop": "Type=Application\nIcon=https://example.invalid/icon.svg",
            }
            for name, entry in launchers.items():
                (applications / name).write_text(f"[Desktop Entry]\n{entry}\n", encoding="utf-8")
            pacman_output = "\n".join([
                *(f"editor {applications / name}" for name in list(launchers)[:3]),
                f"invalid {applications / 'invalid.desktop'}",
                "library /usr/lib/liblibrary.so",
            ])
            rows = [{"name": name} for name in ("editor", "invalid", "library", "missing", "editor")]
            with (patch.object(arch_update_check, "APPLICATIONS", applications),
                  patch.object(arch_update_check, "command", return_value=Mock(returncode=1, stdout=pacman_output)) as cmd):
                arch_update_check.add_pacman_icons(rows)
            cmd.assert_called_once_with("pacman", "-Ql", "--", "editor", "invalid", "library", "missing", timeout=3)
            self.assertEqual([row.get("icon") for row in rows], ["editor-app", None, None, None, "editor-app"])

    def test_flatpak_uses_local_app_icon_but_not_runtime_or_remote_icons(self):
        app = "org.example.Editor"
        with TemporaryDirectory() as directory:
            base = Path(directory)
            desktop = base / f"exports/share/applications/{app}.desktop"
            desktop.parent.mkdir(parents=True)
            image = base / "My Icon.png"
            image.touch()
            desktop.write_text(f"[Desktop Entry]\nType=Application\nIcon={image}\n", encoding="utf-8")
            remote = desktop.with_name("org.example.Other.desktop")
            remote.write_text("[Desktop Entry]\nType=Application\nIcon=https://example.invalid/icon.png\n",
                              encoding="utf-8")
            lines = (f"app/{app}/x86_64/stable\t2\tflathub\n"
                     "app/org.example.Other/x86_64/stable\t3\tflathub\n"
                     "runtime/org.example.Platform/x86_64/1\t1\tflathub\n")
            with (patch.dict(os.environ, FLATPAK_USER_DIR=directory),
                  patch.object(arch_update_check, "command", return_value=Mock(returncode=0, stdout=lines))):
                rows = arch_update_check.flatpak("--user")
            self.assertEqual([row.get("icon") for row in rows], [image.as_uri(), "org.example.Other", None])
            self.assertEqual(rows[0]["target"], f"app/{app}/x86_64/stable")


class PackageDetailsTests(unittest.TestCase):
    def test_details_lookup_is_local_and_keeps_the_exact_flatpak_scope_and_ref(self):
        ref = "runtime/org.example.Platform/x86_64/1"
        for kind, target, args in [
            ("official", "glibc", ("pacman", "-Qi", "--", "glibc")),
            ("aur", "example-git", ("pacman", "-Qi", "--", "example-git")),
            ("flatpak_user", ref, ("flatpak", "info", "--user", "--", ref)),
            ("flatpak_system", ref, ("flatpak", "info", "--system", "--", ref)),
        ]:
            with self.subTest(kind=kind), patch.object(arch_update_check, "command") as cmd:
                cmd.return_value = Mock(returncode=0, stdout="Installed package details\n")
                self.assertEqual(arch_update_check.package_details(kind, target),
                                 {"text": "Installed package details"})
                cmd.assert_called_once_with(*args)

    def test_details_reject_unknown_sources_or_invalid_identifiers_before_running_commands(self):
        with patch.object(arch_update_check, "command") as cmd:
            for kind, target in [("official", "-S"), ("aur", ""), ("flatpak_user", "org.example.App"), ("all", "glibc")]:
                with self.subTest(kind=kind, target=target), self.assertRaises(ValueError):
                    arch_update_check.package_details(kind, target)
            cmd.assert_not_called()


class SessionLockTests(unittest.TestCase):
    def test_skipping_a_timer_run_preserves_the_previous_result(self):
        previous = {"state": "warning", "started": 20, "finished": 30, "phase": "report"}
        units = {
            arch_update_check.UNIT: {
                "LoadState": "loaded", "ActiveState": "inactive", "StateDirectory": "arch-auto-update",
                "Result": "success", "ExecMainStatus": "75", "ExecMainStartTimestamp": "@40",
                "ExecMainExitTimestamp": "@41",
            },
            "arch-auto-update.timer": {"UnitFileState": "enabled", "ActiveState": "active"},
            arch_update_check.PANEL_UNIT: {"LoadState": "not-found"},
        }
        with (patch.object(arch_update_check, "read_state", return_value=previous),
              patch.object(arch_update_check, "unit_properties", side_effect=lambda name, *_: units[name]),
              patch.object(arch_update_check, "manual_running", return_value=True),
              patch.object(arch_update_check, "panel_status", return_value=(False, {}))):
            status = arch_update_check.status()
        self.assertEqual(status["last"], previous)
        self.assertEqual(status["phase"], "manual")

    def test_timer_skips_a_manual_update_then_runs_after_release(self):
        with TemporaryDirectory() as directory, patch.dict(os.environ, XDG_RUNTIME_DIR=directory):
            original = session_lock.lock_file
            with (patch.object(session_lock, "lock_file", lambda _, uid: original(directory, uid)),
                  patch.object(session_lock.subprocess, "run", return_value=Mock(returncode=0)) as wrapped):
                with arch_update_check.manual_lock() as manual:
                    arch_update_check.lock_manual(manual)
                    with patch.object(sys, "stderr", io.StringIO()):
                        self.assertEqual(session_lock.run(os.getuid(), ["timer-command"]), 75)
                    wrapped.assert_not_called()
                self.assertEqual(session_lock.run(os.getuid(), ["timer-command"]), 0)
                wrapped.assert_called_once()

    def test_timer_holds_the_same_lock_during_its_command(self):
        with TemporaryDirectory() as directory, patch.dict(os.environ, XDG_RUNTIME_DIR=directory):
            original = session_lock.lock_file

            def run(*_, **__):
                self.assertTrue(arch_update_check.manual_running())
                return Mock(returncode=0)

            with (patch.object(session_lock, "lock_file", lambda _, uid: original(directory, uid)),
                  patch.object(session_lock.subprocess, "run", side_effect=run)):
                self.assertEqual(session_lock.run(os.getuid(), ["timer-command"]), 0)
            self.assertFalse(arch_update_check.manual_running())

    def test_timer_can_run_without_a_session(self):
        with TemporaryDirectory() as directory:
            original = session_lock.lock_file
            with (patch.object(session_lock, "lock_file", lambda _, uid: original(Path(directory) / "absent", uid)),
                  patch.object(session_lock.subprocess, "run", return_value=Mock(returncode=0)) as wrapped):
                self.assertEqual(session_lock.run(os.getuid(), ["timer-command"]), 0)
                wrapped.assert_called_once()


class DistributionTests(unittest.TestCase):
    def test_zip_contains_only_unprivileged_installer_and_both_widget_ids(self):
        with patch.object(build_zip, "save") as save:
            build_zip.build()
        _, payload = save.call_args.args
        with ZipFile(io.BytesIO(payload)) as bundle:
            names = {name.split("/", 1)[1] for name in bundle.namelist()}
        ids = ("org.lunalith.updatemonitor", "org.patryk.updatemonitor")
        for widget in ids:
            self.assertIn(f"plasmoid/{widget}/contents/code/pacman_update.py", names)
            self.assertNotIn(f"plasmoid/{widget}/contents/code/widget_update.py", names)
            for locale in ("de", "es", "fr", "pl"):
                self.assertIn(f"plasmoid/{widget}/contents/locale/{locale}/LC_MESSAGES/plasma_applet_{widget}.mo", names)
        prefix = tuple(f"plasmoid/{widget}/" for widget in ids)
        self.assertEqual({name for name in names if not name.startswith(prefix)},
                         {"README.md", "LICENSE.txt", "install.sh"})

    def test_standalone_widget_uses_session_language_and_falls_back_to_english(self):
        with patch.object(build_zip, "save") as save:
            build_zip.build(standalone=True)
        _, payload = save.call_args.args
        with TemporaryDirectory() as directory, ZipFile(io.BytesIO(payload)) as bundle:
            widget = Path(directory) / build_zip.WIDGET.name
            bundle.extractall(widget)
            helper = widget / "contents/code/arch_update_check.py"
            for language, title, expected in [
                ("de_DE", "Verfügbare Aktualisierungen: %1", "Ungültige Paketkennung."),
                ("es_MX", "Actualizaciones disponibles: %1", "Identificador de paquete no válido."),
                ("fr_CA", "Mises à jour disponibles : %1", "Identifiant de paquet non valide."),
                ("pl_PL", "Dostępne aktualizacje: %1", "Nieprawidłowy identyfikator pakietu."),
                ("en_GB:pl", None, "Invalid package identifier."),
                ("it_IT", None, "Invalid package identifier."),
            ]:
                with self.subTest(language=language):
                    if title is not None:
                        locale = language.split("_", 1)[0]
                        catalog = f"contents/locale/{locale}/LC_MESSAGES/plasma_applet_{widget.name}.mo"
                        with bundle.open(catalog) as stream:
                            self.assertEqual(gettext.GNUTranslations(stream).gettext("Available updates: %1"), title)
                    env = dict(os.environ, LANGUAGE=language, LC_ALL="C.UTF-8", PYTHONUTF8="1",
                               ARCH_UPDATE_MONITOR_LANGUAGE="")
                    result = subprocess.run([sys.executable, "-B", helper, "--panel-update", "official", "invalid"],
                                            env=env, capture_output=True, encoding="utf-8", timeout=5)
                    self.assertEqual(result.returncode, 1)
                    self.assertIn(expected, result.stderr)

    def test_manual_language_overrides_session_only_for_the_widget(self):
        with patch.object(build_zip, "save") as save:
            build_zip.build(standalone=True)
        _, payload = save.call_args.args
        with TemporaryDirectory() as directory, ZipFile(io.BytesIO(payload)) as bundle:
            widget = Path(directory) / build_zip.WIDGET.name
            bundle.extractall(widget)
            script = bundle.read("contents/ui/TranslationCatalog.js").decode("utf-8")
            catalog = json.loads(script.split("var catalogs = ", 1)[1].rstrip().removesuffix(";"))
            self.assertEqual(catalog["fr"]["Available updates: %1"], "Mises à jour disponibles : %1")
            helper = widget / "contents/code/arch_update_check.py"
            for override, expected in [
                ("fr", "Identifiant de paquet non valide."),
                ("en", "Invalid package identifier."),
                ("", "Nieprawidłowy identyfikator pakietu."),
            ]:
                with self.subTest(override=override):
                    env = dict(os.environ, LANGUAGE="pl_PL", LC_ALL="C.UTF-8", PYTHONUTF8="1",
                               ARCH_UPDATE_MONITOR_LANGUAGE=override)
                    result = subprocess.run([sys.executable, "-B", helper, "--panel-update", "official", "invalid"],
                                            env=env, capture_output=True, encoding="utf-8", timeout=5)
                    self.assertEqual(result.returncode, 1)
                    self.assertIn(expected, result.stderr)

    def test_installer_no_longer_accepts_privileged_modes(self):
        for mode in ("--system", "--with-system", "--uninstall"):
            with self.subTest(mode=mode):
                result = subprocess.run(["bash", ROOT / "install.sh", mode], capture_output=True, timeout=5)
                self.assertNotEqual(result.returncode, 0)


if __name__ == "__main__":
    unittest.main()
