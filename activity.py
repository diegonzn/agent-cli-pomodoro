# Copyright (C) 2026 Diego Nunez Necochea (diegon)
# SPDX-License-Identifier: GPL-3.0-only
"""Build a local activity dashboard from CLI history and completed Codex turns."""

from datetime import datetime, timedelta
from collections import Counter
from contextlib import closing
import json
import base64
import math
import os
from pathlib import Path
import sqlite3
import subprocess
import tempfile

LANGUAGE_MAP = {
    ".swift": "Swift",
    ".py": "Python",
    ".ts": "TypeScript",
    ".tsx": "TypeScript",
    ".js": "JavaScript",
    ".jsx": "JavaScript",
    ".mjs": "JavaScript",
    ".cjs": "JavaScript",
    ".html": "HTML",
    ".htm": "HTML",
    ".css": "CSS",
    ".scss": "CSS",
    ".sh": "Shell",
    ".zsh": "Shell",
    ".bash": "Shell",
    ".go": "Go",
    ".rs": "Rust",
    ".java": "Java",
    ".kt": "Kotlin",
    ".c": "C",
    ".h": "C",
    ".cpp": "C++",
    ".cc": "C++",
    ".hpp": "C++",
    ".cs": "C#",
    ".rb": "Ruby",
    ".php": "PHP",
    ".sql": "SQL",
    ".vue": "Vue",
    ".svelte": "Svelte",
    ".dart": "Dart",
    ".r": "R",
}


def project_language_events(projects, cutoff, today_key):
    """Collect daily file-change counts by language from git history and working tree."""
    counts = Counter()
    seen_roots = set()
    git_projects = set()
    for project in sorted({p for p in projects if p}):
        path = Path(project)
        if not path.is_dir():
            continue
        try:
            root_proc = subprocess.run(
                ["git", "-C", str(path), "rev-parse", "--show-toplevel"],
                capture_output=True, text=True, timeout=2
            )
            if root_proc.returncode != 0:
                continue
            root = root_proc.stdout.strip()
            if not root:
                continue
            git_projects.add(project)
            if root in seen_roots:
                continue
            seen_roots.add(root)
            log_proc = subprocess.run(
                ["git", "-C", root, "log", f"--since=@{int(cutoff)}", "--format=COMMIT:%ct", "--name-only"],
                capture_output=True, text=True, timeout=3
            )
            current_day = None
            if log_proc.returncode == 0:
                for line in log_proc.stdout.splitlines():
                    if line.startswith("COMMIT:"):
                        try:
                            ts = int(line.split(":", 1)[1].strip())
                            current_day = datetime.fromtimestamp(ts).date().isoformat()
                        except ValueError:
                            current_day = None
                    elif current_day and line.strip():
                        lang = LANGUAGE_MAP.get(Path(line.strip()).suffix.lower())
                        if lang:
                            counts[(current_day, lang, project)] += 1
            for cmd in (
                ["git", "-C", root, "diff", "--name-only"],
                ["git", "-C", root, "diff", "--cached", "--name-only"],
            ):
                proc = subprocess.run(cmd, capture_output=True, text=True, timeout=2)
                if proc.returncode == 0:
                    for line in proc.stdout.splitlines():
                        lang = LANGUAGE_MAP.get(Path(line.strip()).suffix.lower())
                        if lang:
                            counts[(today_key, lang, project)] += 1
        except (OSError, subprocess.SubprocessError):
            continue
    return ([{"day": day, "language": lang, "project": project, "count": count}
             for (day, lang, project), count in sorted(counts.items())],
            sorted(git_projects))


def atomic_write(path, content):
    path.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.NamedTemporaryFile(mode="w", encoding="utf-8", dir=path.parent,
                                     delete=False) as stream:
        stream.write(content)
        temporary = Path(stream.name)
    temporary.replace(path)


def records(path, offset=0, markers=()):
    """Read complete JSONL records; skip large unrelated transcript payloads."""
    with path.open("rb") as stream:
        stream.seek(offset)
        while line := stream.readline():
            if not line.endswith(b"\n"):
                break
            position = stream.tell()
            if markers and not any(marker in line[:512] for marker in markers):
                yield position, None
                continue
            try:
                record = json.loads(line)
            except (ValueError, UnicodeError):
                record = None
            yield position, record if isinstance(record, dict) else None


def timestamp(value):
    if isinstance(value, (int, float)) and not isinstance(value, bool) and math.isfinite(value):
        return value / 1000 if value > 100_000_000_000 else value
    if isinstance(value, str):
        try:
            return datetime.fromisoformat(value.replace("Z", "+00:00")).timestamp()
        except (ValueError, OverflowError, OSError):
            pass
    return None


def project_name(value):
    return str(Path(value).expanduser()) if isinstance(value, str) and value else ""


def codex_profiles(home, configured):
    profiles = {home / ".codex", *home.glob(".codex-*/"), *configured}
    if os.environ.get("CODEX_HOME"):
        profiles.add(Path(os.environ["CODEX_HOME"]).expanduser())
    return sorted({path.resolve() for path in profiles if path.is_dir()})


def codex_threads(profile):
    databases = [p for p in profile.glob("state_*.sqlite")
                 if p.stem.split("_")[-1].isdigit()]
    if not databases:
        return {}
    database = max(databases, key=lambda p: int(p.stem.split("_")[-1]))
    with closing(sqlite3.connect(database.as_uri() + "?mode=ro", uri=True, timeout=0.5)) as conn:
        return {row[0]: (project_name(row[1]), Path(row[2]))
                for row in conn.execute("SELECT id, cwd, rollout_path FROM threads")
                if row[0] and row[2]}


def history_events(path, agent, cutoff, threads=None):
    events = []
    for _, row in records(path):
        if not row:
            continue
        if agent == "Codex":
            session = row.get("session_id")
            when = timestamp(row.get("ts"))
            project = (threads or {}).get(session, ("", None))[0]
            message = row.get("text")
        else:
            session = row.get("sessionId" if agent == "Claude Code" else "conversationId")
            when = timestamp(row.get("timestamp"))
            project = project_name(row.get("project" if agent == "Claude Code" else "workspace"))
            message = row.get("display")
        if (not isinstance(session, str) or when is None or when < cutoff
                or not isinstance(message, str) or not message.strip()
                or message.lstrip().startswith("/") or row.get("type") == "slash_command"):
            continue
        events.append({"time": when, "agent": agent, "project": project,
                       "session": agent + ":" + session})
    return events


def completed_turns(path, previous, cutoff):
    """Incrementally cache completed turns, with no message or tool content."""
    stat = path.stat()
    identity = [stat.st_dev, stat.st_ino]
    if (previous.get("identity") != identity or previous.get("offset", 0) > stat.st_size
            or (previous.get("offset") == stat.st_size
                and previous.get("mtime") != stat.st_mtime_ns)):
        previous = {}
    offset = previous.get("offset", 0)
    turns = {turn[0]: turn for turn in previous.get("turns", []) if turn[2] >= cutoff}
    if offset < stat.st_size:
        for offset, row in records(path, offset, (b'"task_complete"',)):
            if not row or row.get("type") != "event_msg":
                continue
            payload = row.get("payload")
            if not isinstance(payload, dict) or payload.get("type") != "task_complete":
                continue
            end = timestamp(payload.get("completed_at")) or timestamp(row.get("timestamp"))
            start = timestamp(payload.get("started_at"))
            duration = payload.get("duration_ms")
            if end is not None and isinstance(duration, (int, float)) and duration >= 0:
                start = end - duration / 1000
            turn = payload.get("turn_id")
            if isinstance(turn, str) and start is not None and end is not None and cutoff <= end and start < end:
                turns[turn] = [turn, start, end]
    return {"identity": identity, "offset": offset, "mtime": stat.st_mtime_ns,
            "turns": list(turns.values())}


def collect(home, directory, history, now=None):
    now = datetime.now().astimezone() if now is None else now
    cutoff = datetime.combine(now.date() - timedelta(days=29), datetime.min.time()).timestamp()
    cache_path = directory / "activity-cache.json"
    try:
        old_cache = json.loads(cache_path.read_text())
        if not isinstance(old_cache, dict):
            old_cache = {}
    except (OSError, ValueError):
        old_cache = {}
    try:
        configured = [Path(p) for p in json.loads((directory / "codex-profiles.json").read_text())]
    except (OSError, ValueError, TypeError):
        configured = []
    new_cache = {}
    prompts, intervals, warnings = {}, [], []
    seen_turns = set()
    def add_history(events):
        counts = Counter()
        for event in events:
            identity = (event["session"], event["time"])
            counts[identity] += 1
            key = (*identity, counts[identity])
            if key not in prompts or not prompts[key]["project"]:
                prompts[key] = event

    for profile in codex_profiles(home, configured):
        try:
            threads = codex_threads(profile)
        except (OSError, sqlite3.Error, ValueError):
            threads = {}
            warnings.append("Some Codex project information is unavailable.")
        history_path = profile / "history.jsonl"
        if history_path.is_file():
            try:
                add_history(history_events(history_path, "Codex", cutoff, threads))
            except OSError:
                warnings.append("Some Codex history could not be read.")
        for session, (project, path) in threads.items():
            try:
                path = path.resolve()
                if not path.is_relative_to(profile) or path.stat().st_mtime < cutoff:
                    continue
                key = str(path)
                entry = completed_turns(path, old_cache.get(key, {}), cutoff)
                new_cache[key] = entry
                for turn, start, end in entry["turns"]:
                    identity = (session, turn)
                    if identity not in seen_turns:
                        seen_turns.add(identity)
                        intervals.append({"start": start, "end": end, "project": project,
                                          "session": "Codex:" + session, "agent": "Codex"})
            except (OSError, ValueError, TypeError):
                warnings.append("Some Codex execution history could not be read.")
    for agent, path in (("Claude Code", home / ".claude/history.jsonl"),
                        ("Antigravity", home / ".gemini/antigravity-cli/history.jsonl")):
        if path.is_file():
            try:
                add_history(history_events(path, agent, cutoff))
            except OSError:
                warnings.append(f"Some {agent} history could not be read.")
    atomic_write(cache_path, json.dumps(new_cache, separators=(",", ":")))
    prompt_times = [event["time"] for event in prompts.values()]
    today_key = now.date().isoformat()
    focus = {day: dict(entry) if isinstance(entry, dict) else entry
             for day, entry in history.items()}
    break_interruptions = 0
    for day, entry in focus.items():
        if not isinstance(entry, dict):
            continue
        breaks = entry.get("breaks")
        if not isinstance(breaks, list) or not breaks:
            continue
        valid_breaks = [(float(b[0]), float(b[1])) for b in breaks
                        if isinstance(b, (list, tuple)) and len(b) == 2
                        and isinstance(b[0], (int, float)) and isinstance(b[1], (int, float))
                        and b[1] > b[0]]
        if not valid_breaks:
            continue
        entry["break_count"] = len(valid_breaks)
        entry["break_total_minutes"] = round(sum((end - start) / 60 for start, end in valid_breaks))
        interrupted_count = 0
        worked_minutes = 0
        for start, end in valid_breaks:
            hits = [t for t in prompt_times if start <= t <= end]
            if hits:
                interrupted_count += 1
                worked_minutes += max(1, round((end - min(hits)) / 60))
        entry["break_minutes"] = worked_minutes
        if day == today_key:
            break_interruptions = interrupted_count
    unique_projects = sorted({event["project"] for event in prompts.values() if event["project"]})
    languages, git_projects = project_language_events(unique_projects, cutoff, today_key)
    return {"today": today_key, "prompts": list(prompts.values()),
            "intervals": intervals, "focus": focus,
            "break_interruptions": break_interruptions,
            "languages": languages,
            "git_projects": git_projects,
            "warnings": sorted(set(warnings))}


def dashboard(home, directory, history, template):
    data = collect(home, directory, history)
    # Only aggregate metadata is embedded. Escape script delimiters even in paths.
    payload = json.dumps(data, ensure_ascii=True).replace("<", "\\u003c")
    output = directory / "activity.html"
    atomic_write(directory / "activity-report.json", payload)
    logo = base64.b64encode((template.parent / "tomato-focus.png").read_bytes()).decode("ascii")
    page = template.read_text().replace("/*ACTIVITY_DATA*/", payload)
    atomic_write(output, page.replace("/*BRAND_ICON*/", logo))
    return output
