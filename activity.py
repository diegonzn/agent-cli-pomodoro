# Copyright (C) 2026 Diego Nunez Necochea (diegon)
# SPDX-License-Identifier: GPL-3.0-only
"""Build a local activity dashboard from CLI history and completed Codex turns."""

from datetime import datetime, timedelta
from collections import Counter, defaultdict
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


def git_output(directory, *args, timeout=2):
    try:
        result = subprocess.run(["git", "-C", str(directory), *args],
                                capture_output=True, timeout=timeout)
    except (OSError, subprocess.SubprocessError):
        return b""
    return result.stdout if result.returncode == 0 else b""


def git_history_paths(root, cutoff):
    output = git_output(root, "log", f"--since=@{int(cutoff)}", "--format=%x00%ct",
                        "--no-show-signature", "--name-only", "-z", timeout=3)
    fields = iter(output.split(b"\0"))
    day = None
    first_path = False
    for field in fields:
        if not field:
            stamp = next(fields, b"")
            day = datetime.fromtimestamp(int(stamp)).date().isoformat() if stamp.isdigit() else None
            first_path = True
        elif day is not None:
            if first_path:
                # Git adds a newline before the first name after each commit header.
                field = field.removeprefix(b"\n")
                first_path = False
            if field:
                yield day, field


def project_language_events(projects, cutoff, today_key):
    """Count Git file changes under the most specific recorded project folder."""
    counts = Counter()
    projects_by_root = defaultdict(dict)
    git_projects = set()
    for project in sorted({p for p in projects if p}):
        path = Path(project)
        if not path.is_dir():
            continue
        root = git_output(path, "rev-parse", "--show-toplevel").removesuffix(b"\n")
        if root:
            projects_by_root[Path(os.fsdecode(root))].setdefault(path.resolve(), project)
            git_projects.add(project)

    for root, project_paths in projects_by_root.items():
        def count(day, filename):
            changed = root / os.fsdecode(filename)
            language = LANGUAGE_MAP.get(changed.suffix.lower())
            if not language:
                return
            for parent in changed.parents:
                if parent in project_paths:
                    counts[(day, language, project_paths[parent])] += 1
                    break

        for day, filename in git_history_paths(root, cutoff):
            count(day, filename)

        working_paths = set()
        for args in (
            ("diff", "--name-only", "-z"),
            ("diff", "--cached", "--name-only", "-z"),
            ("ls-files", "--others", "--exclude-standard", "-z"),
        ):
            working_paths.update(git_output(root, *args).split(b"\0"))
        for filename in working_paths - {b""}:
            count(today_key, filename)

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
    if (previous.get("version") != 3 or previous.get("identity") != identity or previous.get("offset", 0) > stat.st_size
            or (previous.get("offset") == stat.st_size
                and previous.get("mtime") != stat.st_mtime_ns)):
        previous = {}
    offset = previous.get("offset", 0)
    turns = {turn[0]: turn for turn in previous.get("turns", []) if turn[2] >= cutoff}
    contexts = previous.get("contexts", {})
    is_subagent = previous.get("is_subagent", False)
    if offset < stat.st_size:
        for offset, row in records(path, offset, (b'"task_complete"', b'"turn_context"', b'"session_meta"')):
            if not row or not isinstance(payload := row.get("payload"), dict):
                continue
            if row.get("type") == "session_meta":
                source = payload.get("source")
                is_subagent = isinstance(source, dict) and "subagent" in source
                continue
            if row.get("type") == "turn_context":
                turn = payload.get("turn_id")
                if isinstance(turn, str) and (model := model_name(payload.get("model"))):
                    contexts[turn] = [model, model_name(payload.get("effort"))]
                continue
            if row.get("type") != "event_msg" or payload.get("type") != "task_complete":
                continue
            end = timestamp(payload.get("completed_at")) or timestamp(row.get("timestamp"))
            start = timestamp(payload.get("started_at"))
            duration = payload.get("duration_ms")
            if end is not None and isinstance(duration, (int, float)) and duration >= 0:
                start = end - duration / 1000
            turn = payload.get("turn_id")
            if isinstance(turn, str) and start is not None and end is not None and cutoff <= end and start < end:
                model, effort = contexts.pop(turn, turns.get(turn, [None] * 5)[3:])
                turns[turn] = [turn, start, end, model, effort]
    return {"version": 3, "identity": identity, "offset": offset, "mtime": stat.st_mtime_ns,
            "turns": list(turns.values()), "contexts": contexts, "is_subagent": is_subagent}


def model_name(value):
    if isinstance(value, str):
        value = value.strip()
        if value and not value.startswith("<"):
            return value


def external_model_turns(path, previous, cutoff, agent):
    """Keep the first model response per human turn, without caching message text."""
    stat = path.stat()
    identity = [stat.st_dev, stat.st_ino]
    offset = previous.get("offset", 0)
    if (previous.get("identity") != identity or offset > stat.st_size
            or (offset == stat.st_size and previous.get("mtime") != stat.st_mtime_ns)):
        previous, offset = {}, 0
    pending = previous.get("pending")
    turns = [turn for turn in previous.get("turns", []) if turn[0] >= cutoff]
    for offset, row in records(path, offset):
        if not row:
            continue
        if agent == "Claude Code":
            if row.get("isSidechain") or row.get("isMeta"):
                continue
            message = row.get("message")
            if not isinstance(message, dict):
                continue
            content = message.get("content")
            if row.get("type") == "user" and (isinstance(content, str) or
                    isinstance(content, list) and any(
                        isinstance(block, dict) and block.get("type") == "text" for block in content)
                    and not any(isinstance(block, dict) and block.get("type") == "tool_result"
                                for block in content)):
                when = timestamp(row.get("timestamp"))
                pending = [when, project_name(row.get("cwd"))] if when is not None else None
                continue
            if row.get("type") != "assistant":
                continue
            model = model_name(message.get("model"))
            effort = model_name(row.get("perTurnEffort")) or model_name(row.get("effort"))
        else:
            if row.get("source") == "USER_EXPLICIT" and row.get("type") == "USER_INPUT":
                when = timestamp(row.get("created_at"))
                pending = [when, ""] if when is not None else None
                continue
            if row.get("source") != "MODEL":
                continue
            model = model_name(row.get("model"))
            effort = None
        if pending and model:
            when, project = pending
            if when >= cutoff:
                turns.append([when, project, model, effort])
            pending = None
    return {"identity": identity, "offset": offset, "mtime": stat.st_mtime_ns,
            "turns": turns, "pending": pending}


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
    prompts, intervals, models, warnings = {}, [], [], []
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
                for turn, start, end, model, effort in entry["turns"]:
                    identity = (session, turn)
                    if identity not in seen_turns:
                        seen_turns.add(identity)
                        intervals.append({"start": start, "end": end, "project": project,
                                          "session": "Codex:" + session, "agent": "Codex"})
                        if model and not entry["is_subagent"]:
                            models.append({"time": start, "project": project, "agent": "Codex",
                                           "model": model, "effort": effort})
            except (OSError, ValueError, TypeError):
                warnings.append("Some Codex execution history could not be read.")
    for agent, path in (("Claude Code", home / ".claude/history.jsonl"),
                        ("Antigravity", home / ".gemini/antigravity-cli/history.jsonl")):
        if path.is_file():
            try:
                add_history(history_events(path, agent, cutoff))
            except OSError:
                warnings.append(f"Some {agent} history could not be read.")
    claude_sessions = {}
    for path in (home / ".claude/projects").glob("*/*.jsonl"):
        claude_sessions.setdefault(path.stem, []).append(path)
    external_prompts = defaultdict(list)
    for prompt in prompts.values():
        if prompt["agent"] != "Codex":
            external_prompts[prompt["session"]].append(prompt)
    for session, events in external_prompts.items():
        agent, _, identifier = session.partition(":")
        if agent == "Claude Code":
            paths = claude_sessions.get(identifier, [])
        elif Path(identifier).name == identifier and identifier not in (".", ".."):
            paths = [home / ".gemini/antigravity-cli/brain" / identifier
                     / ".system_generated/logs/transcript.jsonl"]
        else:
            continue
        events.sort(key=lambda event: event["time"])
        for path in paths:
            try:
                if path.stat().st_mtime < cutoff:
                    continue
                key = str(path)
                entry = external_model_turns(path, old_cache.get(key, {}), cutoff, agent)
                new_cache[key] = entry
                project_index = 0
                for when, project, model, effort in entry["turns"]:
                    while project_index + 1 < len(events) and events[project_index + 1]["time"] <= when:
                        project_index += 1
                    models.append({"time": when, "project": project or events[project_index]["project"],
                                   "agent": agent, "model": model, "effort": effort})
            except (OSError, ValueError, TypeError):
                continue
    atomic_write(cache_path, json.dumps(new_cache, separators=(",", ":")))
    prompt_times = [event["time"] for event in prompts.values()]
    today_key = now.date().isoformat()
    focus = {day: dict(entry) if isinstance(entry, dict) else entry
             for day, entry in history.items()}
    break_interruptions = 0
    for day, entry in focus.items():
        if not isinstance(entry, dict):
            continue
        partial_sessions = entry.pop("partial_sessions", {})
        if isinstance(partial_sessions, dict):
            partial_seconds = sum(seconds for seconds in partial_sessions.values()
                                  if isinstance(seconds, int) and seconds > 0)
            if partial_seconds:
                entry["partial_seconds"] = partial_seconds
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
    unique_projects = {event["project"] for event in prompts.values()}
    unique_projects.update(event["project"] for event in intervals)
    languages, git_projects = project_language_events(unique_projects, cutoff, today_key)
    return {"today": today_key, "prompts": list(prompts.values()),
            "intervals": intervals, "models": models, "focus": focus,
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
