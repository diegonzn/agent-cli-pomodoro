#!/usr/bin/env python3
# Copyright (C) 2026 Diego Nunez Necochea (diegon)
# SPDX-License-Identifier: GPL-3.0-only
"""One personal Pomodoro clock shared by all terminal sessions on this Mac."""
import argparse
from array import array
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

STATE = Path(os.environ.get("POMODORO_STATE_PATH", str(
    Path.home() / ".local/share/pomodoro/state.json")))
MODES = {25: (25 * 60, 5 * 60), 50: (50 * 60, 10 * 60)}
DEFAULT_MODE = 50
LONG_BREAK = 30 * 60
SET_SIZE = 4
TOMATO_ICON = Path.home() / ".local/share/pomodoro/tomato-alarm.icns"
NOTIFIER_APP = Path.home() / "Applications/Pomodoro.app"


def initial(mode=DEFAULT_MODE):
    return {"phase": "ready", "completed": 0, "deadline": None, "paused": None,
            "mode": mode, "cycle_mode": mode}


def load():
    try:
        state = json.loads(STATE.read_text())
        state.setdefault("mode", DEFAULT_MODE)
        state.setdefault("cycle_mode", state["mode"])
        return state
    except FileNotFoundError:
        return initial()


def advance(state, now):
    """Resolve elapsed intervals using absolute deadlines, even after sleep."""
    messages = []
    if state["deadline"] is None or state["paused"] is not None:
        return messages
    if now >= state["deadline"] and state["phase"] == "focus":
        state["completed"] += 1
        short_break = MODES[state["cycle_mode"]][1]
        duration = LONG_BREAK if state["completed"] == SET_SIZE else short_break
        state["phase"] = "break"
        state["deadline"] += duration
        messages.append(f"Time for a break ({duration // 60} min).")
    if now >= state["deadline"] and state["phase"] == "break":
        if state["completed"] == SET_SIZE:
            state["completed"] = 0
        state["phase"] = "ready"
        state["deadline"] = None
        messages = ["Break finished. Start when you're ready."]
    return messages


def save(state):
    with tempfile.NamedTemporaryFile(mode="w", dir=STATE.parent, delete=False) as stream:
        json.dump(state, stream)
        path = Path(stream.name)
    path.replace(STATE)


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


def play_sound(message, stop_file, native_popup=False):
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
        if not native_popup:
            icon_file = TOMATO_ICON if TOMATO_ICON.exists() else Path(__file__).with_name("tomato-alarm.icns")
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


def notify(message, action="continue"):
    STATE.parent.mkdir(parents=True, exist_ok=True)
    stop_file = STATE.with_suffix(".alarm-stop")
    active_file = STATE.with_suffix(".alarm-active")
    with STATE.with_suffix(".alarm-lock").open("a") as lock:
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            return
        stop_file.unlink(missing_ok=True)
        try:
            notice = STATE.with_suffix(".notice")
            token = uuid.uuid4().hex
            notice.write_text(token)
            active_file.write_text(token)
            native_popup = False
            if NOTIFIER_APP.exists():
                try:
                    result = subprocess.run([
                        "/usr/bin/open", "-n", "-g", "-a", str(NOTIFIER_APP), "--args",
                        message, str(stop_file), str(notice), token, action,
                        str(Path(__file__).resolve()), str(STATE.resolve()),
                    ], check=False, timeout=3)
                    native_popup = result.returncode == 0
                except subprocess.TimeoutExpired:
                    pass
            try:
                if not native_popup:
                    subprocess.run(
                        ["/usr/bin/osascript", "-e",
                         f'display notification {json.dumps(message + " Run pomodoro silence to stop the alarm.")} with title "🍅 Pomodoro"'],
                        check=False, timeout=3,
                    )
            except subprocess.TimeoutExpired:
                pass
            if not stop_file.exists():
                play_sound(message, stop_file, native_popup)
        finally:
            active_file.unlink(missing_ok=True)
            stop_file.unlink(missing_ok=True)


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
            "3": ("settings", "Settings"),
            "0": (None, "Exit"),
        })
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


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("command", nargs="?", default="menu" if sys.stdin.isatty() else "status",
                        choices=["start", "pause", "resume", "reset", "status", "menu",
                                 "classic", "extended", "sound", "silence", "tick"])
    command = parser.parse_args().command
    if command == "menu":
        command = menu()
        if command is None:
            return
    if command == "sound":
        notify("This is a test alarm.", action="test")
        return
    if command == "silence":
        STATE.parent.mkdir(parents=True, exist_ok=True)
        STATE.with_suffix(".alarm-stop").touch()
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
        now = time.time()
        messages = advance(state, now)
        if command == "start" and state["phase"] == "ready":
            mode = state["mode"]
            state.update(phase="focus", deadline=now + MODES[mode][0], paused=None,
                         cycle_mode=mode)
            STATE.with_suffix(".notice").unlink(missing_ok=True)
            messages = []
        elif command == "pause" and state["deadline"] is not None and state["paused"] is None:
            state["paused"] = max(0, state["deadline"] - now)
            state["deadline"] = None
        elif command in ("resume", "start") and state["paused"] is not None:
            state["deadline"] = now + state["paused"]
            state["paused"] = None
        elif command == "reset":
            state = initial(state["mode"])
            STATE.with_suffix(".notice").unlink(missing_ok=True)
            messages = []
        elif command in ("classic", "extended"):
            state["mode"] = 25 if command == "classic" else 50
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
