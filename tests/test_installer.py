# Copyright (C) 2026 Diego Nunez Necochea (diegon)
# SPDX-License-Identifier: GPL-3.0-only
import importlib.util
import os
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch


spec = importlib.util.spec_from_file_location(
    "pomodoro_installer", Path(__file__).resolve().parents[1] / "install-pomodoro.py"
)
installer = importlib.util.module_from_spec(spec)
spec.loader.exec_module(installer)


class InstallerTests(unittest.TestCase):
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
