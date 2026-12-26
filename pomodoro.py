#!/usr/bin/env python3
# Copyright (C) 2026 Diego Nunez Necochea (diegon)
# SPDX-License-Identifier: GPL-3.0-only
"""One personal Pomodoro clock shared by all terminal sessions on this Mac."""
import argparse
from array import array
from datetime import datetime, timedelta
import fcntl
import json
import math
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import time
import uuid
import wave
from urllib.parse import urlencode

STATE = Path(os.environ.get("POMODORO_STATE_PATH", str(
    Path.home() / ".local/share/pomodoro/state.json")))
HISTORY = STATE.with_name("history.json") if STATE.name == "state.json" else STATE.with_suffix(".history.json")
MODES = {25: (25 * 60, 5 * 60), 50: (50 * 60, 10 * 60)}
DEFAULT_MODE = 50
BREAK_CHOICES = (5, 10, 15, 30)
LONG_BREAK = 30 * 60
SET_SIZE = 4
TOMATO_ICON = Path.home() / ".local/share/pomodoro/tomato-focus.icns"
NOTIFIER_APP = Path.home() / "Applications/Pomodoro.app"


def local_day(timestamp):
    return datetime.fromtimestamp(timestamp).strftime("%Y-%m-%d")


def initial(mode=DEFAULT_MODE, day=None):
    return {"phase": "ready", "completed": 0, "deadline": None, "paused": None,
            "mode": mode, "cycle_mode": mode, "day": day or local_day(time.time())}


def load():
    try:
        state = json.loads(STATE.read_text())
        state.setdefault("mode", DEFAULT_MODE)
        state.setdefault("cycle_mode", state["mode"])
        if "day" not in state:
            if state.get("deadline") is not None:
                state["day"] = local_day(state["deadline"])
            else:
                state["day"] = local_day(STATE.stat().st_mtime)
        return state
    except FileNotFoundError:
        return initial()


def reset_for_new_day(state, today):
    state.update(phase="ready", completed=0, deadline=None, paused=None,
                 cycle_mode=state["mode"], day=today)
    state.pop("break_finished", None)
    state.pop("break_started", None)
    state.pop("finished_focus", None)


def advance(state, now):
    """Resolve elapsed intervals using absolute deadlines and reset on a new day."""
    messages = []
    completed_events = []
    today = local_day(now)
    saved_day = state.get("day", today)

    if state["deadline"] is None or state["paused"] is not None:
        if saved_day != today:
            reset_for_new_day(state, today)
        return messages, completed_events

    if now >= state["deadline"] and state["phase"] == "focus":
        focus_deadline = state["deadline"]
        focus_minutes = state["cycle_mode"]
        completed_events.append((local_day(focus_deadline), focus_minutes))
        state["completed"] += 1
        short_break = MODES[focus_minutes][1]
        duration = LONG_BREAK if state["completed"] == SET_SIZE else short_break
        state["phase"] = "break"
        state["break_started"] = focus_deadline
        state["deadline"] += duration
        messages.append(f"Time for a break ({duration // 60} min).")

    if now >= state["deadline"] and state["phase"] == "break":
        if state["completed"] == SET_SIZE:
            state["completed"] = 0
        state["phase"] = "ready"
        state["deadline"] = None
        state["break_finished"] = True
        messages = ["Break finished. Start when you're ready."]

    if saved_day != today and (state["phase"] == "ready" or now >= (state["deadline"] or 0)):
        reset_for_new_day(state, today)
        messages = []

    return messages, completed_events


def write_json(path, data):
    path.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.NamedTemporaryFile(mode="w", dir=path.parent, delete=False) as stream:
        json.dump(data, stream)
        temporary = Path(stream.name)
    temporary.replace(path)


def save(state):
    write_json(STATE, state)


def load_history():
    try:
        data = json.loads(HISTORY.read_text())
        return data if isinstance(data, dict) else {}
    except (FileNotFoundError, json.JSONDecodeError):
        return {}


def record_history(events):
    if not events:
        return
    history = load_history()
    for day, minutes in events:
        entry = history.get(day)
        if not isinstance(entry, dict):
            entry = {"count": 0, "minutes": 0}
        entry["count"] = int(entry.get("count", 0)) + 1
        entry["minutes"] = int(entry.get("minutes", 0)) + int(minutes)
        history[day] = entry
    write_json(HISTORY, history)


def record_finished_focus(state):
    finished = state.get("finished_focus")
    if not finished or finished.get("recorded"):
        return
    if finished["seconds"] > 0:
        history = load_history()
        entry = history.get(finished["day"])
        if not isinstance(entry, dict):
            entry = {"count": 0, "minutes": 0}
        sessions = entry.setdefault("partial_sessions", {})
        if finished["id"] not in sessions:
            sessions[finished["id"]] = finished["seconds"]
            history[finished["day"]] = entry
            write_json(HISTORY, history)
    state["finished_focus"] = {**finished, "recorded": True}


def record_break(day, start, end):
    if end <= start:
        return
    history = load_history()
    entry = history.get(day)
    if not isinstance(entry, dict):
        entry = {"count": 0, "minutes": 0}
    breaks = entry.get("breaks")
    if not isinstance(breaks, list):
        breaks = []
    breaks.append([round(start, 3), round(end, 3)])
    entry["breaks"] = breaks
    history[day] = entry
    write_json(HISTORY, history)


def focus_mix(count, minutes):
    """Infer 25- and 50-minute session counts from the stored aggregate."""
    extra_minutes = minutes - 25 * count
    if count <= 0 or extra_minutes < 0 or extra_minutes % 25:
        return None
    fifty_minute_sessions = extra_minutes // 25
    twentyfive_minute_sessions = count - fifty_minute_sessions
    if not 0 <= fifty_minute_sessions <= count:
        return None
    parts = []
    if twentyfive_minute_sessions:
        parts.append(f"{twentyfive_minute_sessions}×25 min")
    if fifty_minute_sessions:
        parts.append(f"{fifty_minute_sessions}×50 min")
    return " + ".join(parts)


def format_history(days=14, now=None):
    now = time.time() if now is None else now
    history = load_history()
    today = local_day(now)
    today_entry = history.get(today) if isinstance(history.get(today), dict) else {}
    today_count = int(today_entry.get("count", 0))
    today_minutes = int(today_entry.get("minutes", 0))
    today_mix = focus_mix(today_count, today_minutes)
    today_detail = f"; {today_mix}" if today_mix else ""
    lines = [f"Today ({today}): {today_count} focus sessions ({today_minutes} min{today_detail})"]
    cutoff = (datetime.fromtimestamp(now).date() - timedelta(days=max(1, days) - 1)).strftime("%Y-%m-%d")
    rows = []
    for day in sorted(history.keys(), reverse=True):
        if day < cutoff:
            continue
        entry = history[day]
        if not isinstance(entry, dict):
            continue
        count = int(entry.get("count", 0))
        if count <= 0:
            continue
        minutes = int(entry.get("minutes", 0))
        mix = focus_mix(count, minutes)
        detail = f"; {mix}" if mix else ""
        rows.append((day, count, minutes, detail))
    if not rows:
        lines.append("No completed focus sessions recorded in this period.")
        return "\n".join(lines)
    max_count = max(count for _, count, _, _ in rows)
    lines.append("")
    for day, count, minutes, detail in rows:
        bar_len = min(max_count, count, 20)
        bar = "🍅" * bar_len if max_count <= 8 else "█" * bar_len
        lines.append(f"{day}  {count:>2}  ({minutes:>3} min{detail})  {bar}")
    return "\n".join(lines)


def display(state, now):
    phase = state["phase"]
    completed = state["completed"]
    if phase == "ready":
        return f"🍅 ready · {completed}/{SET_SIZE}"
    remaining = state["paused"]
    if remaining is None:
        remaining = state["deadline"] - now
    seconds = max(0, math.ceil(remaining))
    minutes, seconds = divmod(seconds, 60)
    icon = "🍅" if phase == "focus" else "☕"
    index = completed + 1 if phase == "focus" else completed
    pause = " ⏸" if state["paused"] is not None else ""
    return f"{icon} {minutes:02}:{seconds:02} · {index}/{SET_SIZE}{pause}"


def play_sound(message, stop_file, has_reminder=False):
    # A repeating two-tone digital alarm, with short ramps to avoid clicks.
    sample_rate = 22_050
    samples = array("h")
    pulse_length = int(sample_rate * 0.18)
    ramp_length = int(sample_rate * 0.01)
    for _ in range(5):
        for frequency in (880, 1175, 880, 1175):
            for index in range(pulse_length):
                envelope = min(1, index / ramp_length, (pulse_length - index) / ramp_length)
                tone = math.sin(2 * math.pi * frequency * index / sample_rate)
                samples.append(int(24_000 * envelope * tone))
            samples.extend([0] * int(sample_rate * 0.07))
        samples.extend([0] * int(sample_rate * 0.55))
    if sys.byteorder != "little":
        samples.byteswap()
    with tempfile.TemporaryDirectory() as directory:
        alarm = Path(directory) / "alarm.wav"
        with wave.open(str(alarm), "wb") as audio:
            audio.setnchannels(1)
            audio.setsampwidth(2)
            audio.setframerate(sample_rate)
            audio.writeframes(samples.tobytes())
        dialog = None
        if not has_reminder:
            icon_file = TOMATO_ICON if TOMATO_ICON.exists() else Path(__file__).with_name("tomato-focus.icns")
            icon = f'with icon (POSIX file "{icon_file}")' if icon_file.exists() else "with icon note"
            dialog = subprocess.Popen(
                ["/usr/bin/osascript", "-e",
                 f'display dialog {json.dumps(message)} with title "🍅 Pomodoro" '
                 f'buttons {{"Stop alarm"}} default button "Stop alarm" {icon} giving up after 15'],
                stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
            )
        player = None
        try:
            player = subprocess.Popen(["/usr/bin/afplay", str(alarm)])
            deadline = time.monotonic() + 15
            while player.poll() is None and time.monotonic() < deadline:
                if stop_file.exists() or (dialog is not None and dialog.poll() == 0):
                    break
                time.sleep(0.1)
        finally:
            # Only terminate the processes belonging to this alarm.
            for process in (player, dialog):
                if process is not None and process.poll() is None:
                    process.terminate()
                    try:
                        process.wait(timeout=2)
                    except subprocess.TimeoutExpired:
                        process.kill()
                        process.wait()


def alarm_files(action="continue"):
    if action == "test":
        return (
            STATE.with_name(f"{STATE.stem}.test.alarm-stop"),
            STATE.with_name(f"{STATE.stem}.test.alarm-active"),
            STATE.with_name(f"{STATE.stem}.test.notice"),
        )
    return (
        STATE.with_suffix(".alarm-stop"),
        STATE.with_suffix(".alarm-active"),
        STATE.with_suffix(".notice"),
    )


def acquire_alarm_lock(lock, preempt=False, timeout=3.0):
    if not preempt:
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
            return True
        except BlockingIOError:
            return False
    for stop_path in (STATE.with_suffix(".alarm-stop"), STATE.with_name(f"{STATE.stem}.test.alarm-stop")):
        stop_path.touch()
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
            return True
        except BlockingIOError:
            time.sleep(0.05)
    return False


def activity_panel_visible():
    # The panel holds this lock only while shown. The OS releases it on exit.
    try:
        with STATE.with_suffix(".panel-lock").open("rb") as lock:
            try:
                fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
            except BlockingIOError:
                return True
    except OSError:
        pass
    return False


def show_return_panel(timeout=2.0):
    until = time.monotonic() + timeout
    query = urlencode({"state": str(STATE.resolve()), "expires": time.time() + timeout})
    try:
        result = subprocess.run(
            ["/usr/bin/open", "-g", "-b", "io.github.diegonzn.agent-cli-pomodoro.menubar",
             f"agent-cli-pomodoro://return-to-focus?{query}"],
            capture_output=True, check=False, timeout=timeout,
        )
    except (OSError, subprocess.TimeoutExpired):
        return False
    if result.returncode != 0:
        return False
    while time.monotonic() < until:
        if activity_panel_visible():
            return True
        time.sleep(0.05)
    return False


def notifier_app():
    try:
        return Path(os.fsdecode((Path.home() / ".local/share/pomodoro/notifier-app").read_bytes()))
    except OSError:
        return NOTIFIER_APP


def notify(message, action="continue"):
    STATE.parent.mkdir(parents=True, exist_ok=True)
    stop_file, active_file, notice = alarm_files(action)
    with STATE.with_suffix(".alarm-lock").open("a") as lock:
        if not acquire_alarm_lock(lock, preempt=(action != "test")):
            return
        stop_file.unlink(missing_ok=True)
        token = uuid.uuid4().hex
        try:
            notice.write_text(token)
            active_file.write_text(token)
            has_reminder = action != "test" and activity_panel_visible()
            if action == "resume" and not has_reminder:
                has_reminder = show_return_panel()
            reminder_app = notifier_app() if not has_reminder else None
            if reminder_app is not None and reminder_app.exists():
                try:
                    result = subprocess.run([
                        "/usr/bin/open", "-n", "-a", str(reminder_app), "--args",
                        message, str(stop_file), str(notice), token, action,
                        str(Path(__file__).resolve()), str(STATE.resolve()),
                    ], check=False, timeout=3)
                    has_reminder = result.returncode == 0
                except subprocess.TimeoutExpired:
                    pass
            try:
                if not has_reminder:
                    subprocess.run(
                        ["/usr/bin/osascript", "-e",
                         f'display notification {json.dumps(message + " Run pomodoro silence to stop the alarm.")} with title "🍅 Pomodoro"'],
                        check=False, timeout=3,
                    )
            except subprocess.TimeoutExpired:
                pass
            if not stop_file.exists():
                play_sound(message, stop_file, has_reminder)
        finally:
            try:
                if active_file.exists() and active_file.read_text() == token:
                    active_file.unlink(missing_ok=True)
                    stop_file.unlink(missing_ok=True)
            except OSError:
                pass


def choose(options):
    for key, (_, label) in options.items():
        print(f"  {key}. {label}")
    if not sys.stdin.isatty():
        return None
    while True:
        try:
            choice = input("\nChoose an option: ").strip()
        except (EOFError, KeyboardInterrupt):
            print()
            return None
        if choice in options:
            return options[choice][0]
        print("Choose a number from the menu.")


def menu():
    while True:
        now = time.time()
        state = load()
        advance(state, now)
        mode = state["mode"]
        print(f"\n{display(state, now)}\nMode: {mode}/{MODES[mode][1] // 60}\n")
        if state["phase"] == "ready":
            action = ("start", "Start Pomodoro")
        elif state["paused"] is not None:
            action = ("resume", "Resume")
        else:
            action = ("pause", "Pause")
        selected = choose({
            "1": action,
            "2": ("silence", "Stop alarm"),
            "3": ("history", "Daily history"),
            "4": ("settings", "Settings"),
            "5": ("activity", "Activity dashboard"),
            "0": (None, "Exit"),
        })
        if selected == "history":
            print(f"\n{format_history(now=now)}")
            continue
        if selected == "activity":
            open_activity()
            continue
        if selected != "settings":
            return selected
        print("\nSettings\n")
        selected = choose({
            "1": ("classic", "Classic mode (25/5)" + (" ✓" if mode == 25 else "")),
            "2": ("extended", "Extended mode (50/10)" + (" ✓" if mode == 50 else "")),
            "3": ("sound", "Test alarm"),
            "4": ("reset", "Reset cycle count"),
            "0": ("back", "Back"),
        })
        if selected != "back":
            return selected


def open_activity(open_window=True, browser=False):
    if open_window and not browser:
        try:
            result = subprocess.run(
                ["open", "-b", "io.github.diegonzn.agent-cli-pomodoro.menubar",
                 "agent-cli-pomodoro://activity"],
                capture_output=True, check=False,
            )
            if result.returncode == 0:
                return
        except OSError:
            pass
    source = Path(__file__).resolve().parent
    if not (source / "activity.py").is_file():
        source = Path.home() / ".local/share/pomodoro"
    sys.path.insert(0, str(source))
    from activity import dashboard
    try:
        STATE.parent.mkdir(parents=True, exist_ok=True)
        with STATE.with_suffix(".activity-lock").open("a") as lock:
            fcntl.flock(lock, fcntl.LOCK_EX)
            output = dashboard(Path.home(), STATE.parent, load_history(), source / "activity-template.html")
        print(output)
        if open_window:
            subprocess.run(["open", str(output)], check=True)
    except (OSError, ValueError, subprocess.CalledProcessError) as error:
        raise SystemExit(f"Could not open activity dashboard: {error}") from error


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("command", nargs="?", default="menu" if sys.stdin.isatty() else "status",
                        choices=["start", "pause", "resume", "finish", "start-break", "dismiss-finish",
                                 "skip-break", "reset", "status", "menu",
                                 "classic", "extended", "sound", "silence", "history", "activity", "tick"])
    parser.add_argument("--minutes", type=int, choices=BREAK_CHOICES, help="Duration for start-break.")
    parser.add_argument("--days", type=int, default=14,
                        help="Number of days to show with the history command.")
    parser.add_argument("--no-open", action="store_true",
                        help="Generate the activity report without opening a window.")
    parser.add_argument("--browser", action="store_true",
                        help="Open the activity report in the default browser.")
    args = parser.parse_args()
    command = args.command
    if command == "menu":
        command = menu()
        if command is None:
            return
    if command == "history":
        print(format_history(days=args.days))
        return
    if command == "activity":
        open_activity(open_window=not args.no_open, browser=args.browser)
        return
    if command == "sound":
        notify("This is a test alarm.", action="test")
        return
    if command == "silence":
        STATE.parent.mkdir(parents=True, exist_ok=True)
        STATE.with_suffix(".alarm-stop").touch()
        test_stop, test_active, _ = alarm_files("test")
        if test_active.exists():
            test_stop.touch()
        print("Alarm silenced.")
        return
    now = time.time()
    if command == "status":
        state = load()
        advance(state, now)
        print(display(state, now))
        return

    STATE.parent.mkdir(parents=True, exist_ok=True)
    with STATE.with_suffix(".lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        state = load()
        previous = state.copy()
        record_finished_focus(state)
        now = time.time()
        messages, completed_events = advance(state, now)
        if command == "start" and state["phase"] == "ready":
            break_start = state.pop("break_started", None)
            if (isinstance(break_start, (int, float))
                    and break_start < now
                    and local_day(break_start) == local_day(now)):
                record_break(local_day(break_start), break_start, now)
            mode = state["mode"]
            state.update(phase="focus", deadline=now + MODES[mode][0], paused=None,
                         cycle_mode=mode, day=local_day(now))
            state.pop("break_finished", None)
            state.pop("finished_focus", None)
            if STATE.with_suffix(".alarm-active").exists():
                STATE.with_suffix(".alarm-stop").touch()
            STATE.with_suffix(".notice").unlink(missing_ok=True)
            messages = []
        elif command == "pause" and state["deadline"] is not None and state["paused"] is None:
            state["paused"] = max(0, state["deadline"] - now)
            state["deadline"] = None
        elif command in ("resume", "start") and state["paused"] is not None:
            state["deadline"] = now + state["paused"]
            state["paused"] = None
        elif command == "finish" and state["phase"] == "focus":
            remaining = state["paused"] if state["paused"] is not None else state["deadline"] - now
            planned = MODES[state["cycle_mode"]][0]
            elapsed = max(0, planned - math.ceil(remaining))
            today = local_day(now)
            if state["day"] != today:
                state["completed"] = 0
            state.update(phase="ready", deadline=None, paused=None, day=today,
                         finished_focus={"id": uuid.uuid4().hex, "day": today, "seconds": elapsed})
            # Persist the intent first so a retry can finish recording the same session.
            save(state)
            record_finished_focus(state)
        elif command == "start-break" and state.get("finished_focus"):
            state.pop("finished_focus")
            duration = args.minutes * 60 if args.minutes is not None else MODES[state["cycle_mode"]][1]
            state.update(phase="break", deadline=now + duration, paused=None, break_started=now)
        elif command == "skip-break" and state["phase"] == "break":
            break_start = state.pop("break_started", None)
            if isinstance(break_start, (int, float)) and local_day(break_start) == local_day(now):
                record_break(local_day(break_start), break_start, now)
            state.update(phase="ready", deadline=None, paused=None, break_finished=True)
            if state["completed"] == SET_SIZE:
                state["completed"] = 0
            if STATE.with_suffix(".alarm-active").exists():
                STATE.with_suffix(".alarm-stop").touch()
            STATE.with_suffix(".notice").unlink(missing_ok=True)
        elif command == "dismiss-finish":
            state.pop("finished_focus", None)
        elif command == "reset":
            state = initial(state["mode"], day=local_day(now))
            STATE.with_suffix(".notice").unlink(missing_ok=True)
            messages = []
        elif command in ("classic", "extended"):
            state["mode"] = 25 if command == "classic" else 50
        record_history(completed_events)
        if state != previous:
            save(state)

    if command != "tick":
        print(display(state, now))
    if command in ("classic", "extended"):
        mode = state["mode"]
        print(f"Mode: {mode}/{MODES[mode][1] // 60} (next Pomodoro)")
    for message in messages:
        notify(message, action="resume" if state["phase"] == "ready" else "continue")


if __name__ == "__main__":
    main()
