# Copyright (C) 2026 Diego Nunez Necochea (diegon)
# SPDX-License-Identifier: GPL-3.0-only
import importlib.util
import fcntl
import json
import os
from datetime import datetime
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch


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

    def test_visible_panel_replaces_reminder_but_keeps_alarm(self):
        notifier = self.state_path.with_name("Pomodoro.app")
        notifier.mkdir()
        with self.state_path.with_suffix(".panel-lock").open("w") as lock, \
                patch.object(self.mod, "notifier_app", return_value=notifier), \
                patch.object(self.mod.subprocess, "run") as run, \
                patch.object(self.mod, "play_sound") as sound:
            run.return_value.returncode = 0
            fcntl.flock(lock, fcntl.LOCK_EX)
            self.mod.notify("Time for a break")
            run.assert_not_called()
            sound.assert_called_once_with("Time for a break",
                                          self.state_path.with_suffix(".alarm-stop"), True)

            self.mod.notify("Test alarm", action="test")
            self.assertEqual(run.call_args.args[0][0], "/usr/bin/open")
            run.reset_mock()

            fcntl.flock(lock, fcntl.LOCK_UN)
            self.mod.notify("Time for a break")
            self.assertEqual(run.call_args.args[0][0], "/usr/bin/open")

    def test_break_end_opens_panel_and_falls_back_if_it_does_not_respond(self):
        notifier = self.state_path.with_name("Pomodoro.app")
        notifier.mkdir()
        for responds in (True, False):
            with self.subTest(responds=responds), \
                    patch.object(self.mod, "notifier_app", return_value=notifier), \
                    patch.object(self.mod, "activity_panel_visible", return_value=False), \
                    patch.object(self.mod, "show_return_panel", return_value=responds) as show, \
                    patch.object(self.mod.subprocess, "run") as run, \
                    patch.object(self.mod, "play_sound"):
                run.return_value.returncode = 0
                self.mod.notify("Break finished", action="resume")
                show.assert_called_once_with()
                if responds:
                    run.assert_not_called()
                else:
                    self.assertEqual(run.call_args.args[0][1:4], ["-n", "-a", str(notifier)])

    def test_break_completion_remains_available_until_focus_starts(self):
        now = ts(2026, 12, 23, 9)
        state = self.mod.initial(day=self.mod.local_day(now))
        state.update(phase="break", completed=4, deadline=now)
        messages, _ = self.mod.advance(state, now)
        self.assertTrue(messages)
        self.assertEqual(state["phase"], "ready")
        self.assertTrue(state["break_finished"])
        self.mod.save(state)
        with patch.object(self.mod.sys, "argv", ["pomodoro", "start"]), \
                patch.object(self.mod.time, "time", return_value=now):
            self.mod.main()
        self.assertEqual(self.mod.load()["phase"], "focus")
        self.assertNotIn("break_finished", self.mod.load())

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

    def test_finish_focus_records_elapsed_time_and_offers_optional_break(self):
        now = ts(2026, 12, 23, 9)
        day = self.mod.local_day(now)
        for paused in (False, True):
            with self.subTest(paused=paused):
                state = self.mod.initial(25, day)
                state.update(phase="focus", completed=2,
                             deadline=None if paused else now + 1267,
                             paused=1267 if paused else None)
                self.mod.save(state)
                self.mod.write_json(self.mod.HISTORY, {day: {"count": 2, "minutes": 50}})

                def command(name, *args):
                    with patch.object(self.mod.sys, "argv", ["pomodoro", name, *args]), \
                            patch.object(self.mod.time, "time", return_value=now):
                        self.mod.main()
                    return self.mod.load()

                finished = command("finish")
                self.assertEqual(finished["phase"], "ready")
                self.assertEqual(finished["completed"], 2)
                self.assertEqual(finished["finished_focus"]["seconds"], 233)
                # Simulate retrying after history was written but before state acknowledged it.
                finished["finished_focus"]["recorded"] = False
                self.mod.save(finished)
                command("finish")
                history = self.mod.load_history()[day]
                self.assertEqual((history["count"], history["minutes"]), (2, 50))
                self.assertEqual(list(history["partial_sessions"].values()), [233])

                if paused:
                    resting = command("start-break", "--minutes", "15")
                    self.assertEqual(resting["phase"], "break")
                    self.assertEqual(resting["deadline"], now + 900)
                    self.assertEqual(resting["completed"], 2)
                    self.assertNotIn("finished_focus", resting)
                    skipped = command("skip-break")
                    self.assertEqual(skipped["phase"], "ready")
                    self.assertTrue(skipped["break_finished"])
                    self.assertIsNone(skipped["deadline"])
                    self.assertEqual(skipped["completed"], 2)
                else:
                    dismissed = command("dismiss-finish")
                    self.assertEqual(dismissed["phase"], "ready")
                    self.assertNotIn("finished_focus", dismissed)

    def test_alarm_files_isolate_test_from_real(self):
        real = self.mod.alarm_files("continue")
        test = self.mod.alarm_files("test")
        for real_path, test_path in zip(real, test):
            self.assertNotEqual(real_path, test_path)


if __name__ == "__main__":
    unittest.main()
