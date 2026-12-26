# Copyright (C) 2026 Diego Nunez Necochea (diegon)
# SPDX-License-Identifier: GPL-3.0-only
from datetime import datetime, timezone
from contextlib import closing
import json
import os
from pathlib import Path
import sqlite3
import subprocess
import tempfile
import unittest
from unittest.mock import patch

import activity


class ActivityTests(unittest.TestCase):
    def test_languages_for_nested_projects_and_untracked_files(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary).resolve()
            first = root / "first"
            second = root / "second"
            first.mkdir()
            second.mkdir()

            def git(*args):
                subprocess.run(["git", "-C", str(root), *args], check=True, capture_output=True)

            git("init")
            git("config", "user.email", "test@example.com")
            git("config", "user.name", "Test")
            git("config", "core.quotePath", "true")
            (first / "é.py").write_text("initial")
            (second / "\nother.swift").write_text("initial")
            (root / ".gitignore").write_text("ignored.rs\n")
            git("add", ".")
            git("commit", "-m", "Initial files")
            (first / "é.py").write_text("changed")
            git("add", ".")
            (first / "é.py").write_text("changed again")
            (second / "new.rs").touch()
            (second / "ignored.rs").touch()

            now = datetime.now()
            today = now.date().isoformat()
            projects = [str(root), str(first), str(second)]
            events, git_projects = activity.project_language_events(
                projects, now.timestamp() - 86400, today)
            self.assertEqual(git_projects, sorted(projects))
            self.assertEqual({(row["project"], row["language"]): row["count"] for row in events},
                             {(str(first), "Python"): 2, (str(second), "Swift"): 1,
                              (str(second), "Rust"): 1})

    def test_history_and_incremental_completed_turns(self):
        with tempfile.TemporaryDirectory() as temporary:
            home = Path(temporary)
            profile = home / ".codex"
            profile.mkdir()
            environment = patch.dict(os.environ, {"CODEX_HOME": str(profile)})
            environment.start()
            self.addCleanup(environment.stop)
            transcript = profile / "rollout.jsonl"
            now = datetime(2026, 12, 23, 12, tzinfo=timezone.utc)
            stamp = now.timestamp() - 60
            prompt = {"session_id": "session", "ts": stamp, "text": "PRIVATE MESSAGE"}
            (profile / "history.jsonl").write_text(json.dumps(prompt) + "\n" + json.dumps(prompt) + "\n")
            with closing(sqlite3.connect(profile / "state_1.sqlite")) as conn, conn:
                conn.execute("CREATE TABLE threads (id, cwd, rollout_path)")
                conn.execute("INSERT INTO threads VALUES (?, ?, ?)",
                             ("session", "/project", str(transcript)))
            def turn(identifier, start):
                return {"type": "event_msg", "timestamp": now.isoformat(),
                        "payload": {"type": "task_complete", "turn_id": identifier,
                                    "started_at": start, "completed_at": start + 30,
                                    "duration_ms": 30000, "last_agent_message": "PRIVATE RESPONSE"}}
            transcript.write_text(json.dumps(turn("one", stamp)) + "\n")
            for path, row in (
                (home / ".claude/history.jsonl", {"sessionId": "c", "timestamp": stamp*1000,
                    "project": "/project", "display": "PRIVATE MESSAGE"}),
                (home / ".gemini/antigravity-cli/history.jsonl", {"conversationId": "a",
                    "timestamp": stamp*1000, "workspace": "/project", "display": "PRIVATE MESSAGE"}),
            ):
                path.parent.mkdir(parents=True)
                path.write_text(json.dumps(row) + "\n")
            directory = home / "report"
            data = activity.collect(home, directory, {}, now)
            self.assertEqual(len(data["prompts"]), 4)
            self.assertEqual(len(data["intervals"]), 1)
            self.assertEqual(data["intervals"][0]["end"] - data["intervals"][0]["start"], 30)
            self.assertEqual({row["agent"] for row in data["prompts"]}, {"Codex", "Claude Code", "Antigravity"})
            self.assertNotIn("PRIVATE", json.dumps(data))
            with transcript.open("a") as stream:
                stream.write(json.dumps(turn("two", stamp+30)))
            self.assertEqual(len(activity.collect(home, directory, {}, now)["intervals"]), 1)
            with transcript.open("a") as stream:
                stream.write("\n")
            self.assertEqual(len(activity.collect(home, directory, {}, now)["intervals"]), 2)
            self.assertEqual(len(activity.collect(home, directory, {}, now)["intervals"]), 2)
            self.assertNotIn("PRIVATE", (directory / "activity-cache.json").read_text())

            interval_project = home / "interval-only"
            interval_project.mkdir()
            subprocess.run(["git", "-C", str(interval_project), "init"],
                           check=True, capture_output=True)
            (interval_project / "main.py").touch()
            with closing(sqlite3.connect(profile / "state_1.sqlite")) as conn, conn:
                conn.execute("INSERT INTO threads VALUES (?, ?, ?)",
                             ("interval-only", str(interval_project), str(profile / "interval.jsonl")))
            (profile / "interval.jsonl").write_text(json.dumps(turn("interval-only", stamp)) + "\n")
            data = activity.collect(home, directory, {}, now)
            self.assertIn(str(interval_project), data["git_projects"])
            self.assertTrue(any(row["project"] == str(interval_project) and row["language"] == "Python"
                                for row in data["languages"]))


if __name__ == "__main__":
    unittest.main()
