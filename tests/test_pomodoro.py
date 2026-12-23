# Copyright (C) 2026 Diego Nunez Necochea (diegon)
# SPDX-License-Identifier: GPL-3.0-only
import importlib.util
import json
import os
from datetime import datetime
from pathlib import Path
import tempfile
import unittest


def load_module(state_path):
    os.environ["POMODORO_STATE_PATH"] = str(state_path)
    path = Path(__file__).resolve().parent.parent / "pomodoro.py"
    spec = importlib.util.spec_from_file_location("pomodoro_under_test", path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def ts(year, month, day, hour, minute=0):
    return datetime(year, month, day, hour, minute).timestamp()


class PomodoroTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.state_path = Path(self.tmp.name) / "state.json"
        self.mod = load_module(self.state_path)

    def tearDown(self):
        self.tmp.cleanup()
        os.environ.pop("POMODORO_STATE_PATH", None)

    def test_day_rollover_resets_paused_and_ready_state_keeping_mode(self):
        state = {"phase": "ready", "completed": 3, "deadline": None, "paused": None,
                 "mode": 25, "cycle_mode": 25, "day": "2026-12-22"}
        messages, events = self.mod.advance(state, ts(2026, 12, 23, 9))
        self.assertEqual(messages, [])
        self.assertEqual(events, [])
        self.assertEqual(state["completed"], 0)
        self.assertEqual(state["phase"], "ready")
        self.assertEqual(state["mode"], 25)
        self.assertEqual(state["day"], "2026-12-23")

        paused = {"phase": "focus", "completed": 2, "deadline": None, "paused": 1200,
                  "mode": 50, "cycle_mode": 50, "day": "2026-12-22"}
        messages, events = self.mod.advance(paused, ts(2026, 12, 23, 9))
        self.assertEqual(messages, [])
        self.assertEqual(events, [])
        self.assertEqual(paused["completed"], 0)
        self.assertEqual(paused["phase"], "ready")
        self.assertIsNone(paused["paused"])
        self.assertEqual(paused["mode"], 50)
        self.assertEqual(paused["day"], "2026-12-23")

    def test_overnight_finished_focus_records_history_and_suppresses_stale_alarm(self):
        deadline = ts(2026, 12, 22, 18, 50)
        state = {"phase": "focus", "completed": 1, "deadline": deadline, "paused": None,
                 "mode": 50, "cycle_mode": 50, "day": "2026-12-22"}
        messages, events = self.mod.advance(state, ts(2026, 12, 23, 9))
        self.assertEqual(messages, [])
        self.assertEqual(events, [("2026-12-22", 50)])
        self.assertEqual(state["phase"], "ready")
        self.assertEqual(state["completed"], 0)
        self.assertEqual(state["day"], "2026-12-23")

        self.mod.record_history(events)
        history = json.loads(self.mod.HISTORY.read_text())
        self.assertEqual(history, {"2026-12-22": {"count": 1, "minutes": 50}})

    def test_same_day_focus_completion_records_once_and_emits_break_message(self):
        deadline = ts(2026, 12, 23, 10, 50)
        state = {"phase": "focus", "completed": 0, "deadline": deadline, "paused": None,
                 "mode": 50, "cycle_mode": 50, "day": "2026-12-23"}
        messages, events = self.mod.advance(state, ts(2026, 12, 23, 10, 51))
        self.assertEqual(messages, ["Time for a break (10 min)."])
        self.assertEqual(events, [("2026-12-23", 50)])
        self.assertEqual(state["phase"], "break")
        self.assertEqual(state["completed"], 1)

        messages2, events2 = self.mod.advance(state, ts(2026, 12, 23, 10, 52))
        self.assertEqual(messages2, [])
        self.assertEqual(events2, [])

    def test_active_focus_across_midnight_is_not_cut_short(self):
        deadline = ts(2026, 12, 24, 0, 20)
        state = {"phase": "focus", "completed": 1, "deadline": deadline, "paused": None,
                 "mode": 50, "cycle_mode": 50, "day": "2026-12-23"}
        messages, events = self.mod.advance(state, ts(2026, 12, 24, 0, 5))
        self.assertEqual(messages, [])
        self.assertEqual(events, [])
        self.assertEqual(state["phase"], "focus")
        self.assertEqual(state["completed"], 1)

    def test_legacy_state_infers_day_from_deadline(self):
        deadline = ts(2026, 12, 23, 11, 3)
        self.state_path.write_text(json.dumps({
            "phase": "focus", "completed": 1, "deadline": deadline,
            "paused": None, "mode": 50, "cycle_mode": 50,
        }))
        loaded = self.mod.load()
        self.assertEqual(loaded["day"], "2026-12-23")

    def test_history_formatting_and_reset_preserves_history(self):
        self.mod.record_history([
            ("2026-12-22", 50),
            ("2026-12-23", 50),
            ("2026-12-23", 25),
        ])
        output = self.mod.format_history(days=7, now=ts(2026, 12, 23, 12))
        self.assertIn(
            "Today (2026-12-23): 2 focus sessions (75 min; 1×25 min + 1×50 min)", output)
        self.assertIn("(75 min; 1×25 min + 1×50 min)", output)
        self.assertIn("2026-12-22   1  ( 50 min; 1×50 min)", output)

        # Even if state resets, history remains untouched.
        self.mod.save(self.mod.initial(50, day="2026-12-23"))
        self.assertEqual(self.mod.load_history()["2026-12-23"], {"count": 2, "minutes": 75})

    def test_history_shows_mode_mix_for_five_sessions(self):
        self.mod.record_history([
            ("2026-12-23", 25),
            ("2026-12-23", 25),
            ("2026-12-23", 50),
            ("2026-12-23", 50),
            ("2026-12-23", 50),
        ])
        output = self.mod.format_history(days=1, now=ts(2026, 12, 23, 12))
        self.assertIn("Today (2026-12-23): 5 focus sessions (200 min; 2×25 min + 3×50 min)", output)

    def test_alarm_files_isolate_test_from_real(self):
        real = self.mod.alarm_files("continue")
        test = self.mod.alarm_files("test")
        for real_path, test_path in zip(real, test):
            self.assertNotEqual(real_path, test_path)


if __name__ == "__main__":
    unittest.main()
