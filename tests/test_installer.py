# Copyright (C) 2026 Diego Nunez Necochea (diegon)
# SPDX-License-Identifier: GPL-3.0-only
import importlib.util
import os
from pathlib import Path
import plistlib
import tempfile
import unittest
from unittest.mock import patch


spec = importlib.util.spec_from_file_location(
    "pomodoro_installer", Path(__file__).resolve().parents[1] / "install-pomodoro.py"
)
installer = importlib.util.module_from_spec(spec)
spec.loader.exec_module(installer)


class InstallerTests(unittest.TestCase):
    def test_reused_system_menubar_uses_its_embedded_notifier(self):
        with tempfile.TemporaryDirectory() as temporary:
            fixture = Path(temporary)
            home = fixture / "user"
            system_apps = fixture / "system-apps"
            packaged = fixture / "packaged"
            menubar = system_apps / "PomodoroBar.app"
            (menubar / "Contents").mkdir(parents=True)
            (menubar / "Contents/Info.plist").write_bytes(
                plistlib.dumps({"PomodoroBuildHash": "matching-build"})
            )

            def reuse_or_install(app, *_args, **_kwargs):
                return app, app != menubar

            with patch.object(installer, "discover_codex", return_value=[]), \
                    patch.object(installer, "cli_is_installed", return_value=False), \
                    patch.object(installer, "install_prebuilt_app_bundle", side_effect=reuse_or_install) as copy:
                _, agent, updated = installer.install(home, prebuilt_apps=packaged,
                                                       applications_dir=system_apps)
                self.assertTrue(updated)
                self.assertEqual([call.args[0] for call in copy.call_args_list], [
                    menubar,
                ])
                self.assertEqual((home / ".local/share/pomodoro/notifier-app").read_text(),
                                 str(menubar / installer.INTERNAL_NOTIFIER))
                self.assertEqual(plistlib.loads(agent.read_bytes())["ProgramArguments"][0],
                                 str(menubar / "Contents/MacOS/PomodoroMenuBar"))
                self.assertEqual((home / ".local/share/pomodoro/menubar-build").read_text(),
                                 "matching-build")
                _, _, updated_again = installer.install(home, prebuilt_apps=packaged,
                                                         applications_dir=system_apps)
                self.assertFalse(updated_again)

    def test_migration_retires_only_known_legacy_apps(self):
        with tempfile.TemporaryDirectory() as temporary:
            home = Path(temporary)
            applications = home / "Applications"
            notifier = applications / "Pomodoro.app"
            menubar = applications / installer.APP_NAME
            for app, bundle_id, executable in (
                (notifier, installer.NOTIFIER_ID, "PomodoroNotifier"),
                (menubar, installer.MENUBAR_ID, "PomodoroMenuBar"),
            ):
                (app / "Contents").mkdir(parents=True)
                (app / "Contents/Info.plist").write_bytes(plistlib.dumps({
                    "CFBundleIdentifier": bundle_id,
                    "CFBundleExecutable": executable,
                    "PomodoroBuildHash": "legacy-build",
                }))

            installer.retire_legacy_apps(home, menubar)
            installer.retire_legacy_apps(home, menubar)
            self.assertFalse(notifier.exists())
            self.assertTrue(menubar.exists())
            backups = home / ".local/share/pomodoro/previous-apps"
            self.assertEqual(len(list(backups.glob("*/Pomodoro/Contents/Info.plist"))), 1)

            (notifier / "Contents").mkdir(parents=True)
            (notifier / "Contents/Info.plist").write_bytes(plistlib.dumps({
                "CFBundleIdentifier": "unrelated.app",
            }))
            installer.retire_legacy_apps(home, menubar)
            self.assertTrue(notifier.exists())

    def test_detects_nvm_cli_without_an_interactive_shell(self):
        with tempfile.TemporaryDirectory() as temporary:
            home = Path(temporary)
            binary_dir = home / ".nvm/versions/node/v24.0.0/bin"
            binary_dir.mkdir(parents=True)
            for command in ("codex", "claude", "agy"):
                executable = binary_dir / command
                executable.write_text("#!/bin/sh\n")
                executable.chmod(0o755)
            with patch.dict(os.environ), patch.object(installer.shutil, "which", return_value=None):
                os.environ.pop("CODEX_HOME", None)
                self.assertEqual(installer.discover_codex(home, ()), [(home / ".codex").resolve()])
                self.assertTrue(installer.cli_is_installed(home, "claude"))
                self.assertTrue(installer.cli_is_installed(home, "agy"))
                self.assertFalse(installer.cli_is_installed(home, "missing"))


if __name__ == "__main__":
    unittest.main()
