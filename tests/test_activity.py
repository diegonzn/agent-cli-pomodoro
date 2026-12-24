# Copyright (C) 2026 Diego Nunez Necochea (diegon)
# SPDX-License-Identifier: GPL-3.0-only
from datetime import datetime, timezone
from contextlib import closing
import json
import os
from pathlib import Path
import sqlite3
import tempfile
import unittest
from unittest.mock import patch

import activity


class ActivityTests(unittest.TestCase):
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


if __name__ == "__main__":
    unittest.main()
