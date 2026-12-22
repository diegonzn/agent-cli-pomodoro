# Copyright (C) 2026 Diego Nunez Necochea (diegon)
# SPDX-License-Identifier: GPL-3.0-only
"""Local, dependency-free MCP footer for Codex CLI."""
import json
import math
import shutil
import sqlite3
import subprocess
import sys
import time
from pathlib import Path

RESOURCE = "ui://context-footer/footer"
BRANCH_CACHE = {}
COMPACTION_CACHE = {}
CODEX_HOME = Path(__file__).resolve().parent.parent


def compactions(thread_id):
    """Count persisted compactions for the displayed thread, incrementally."""
    if not isinstance(thread_id, str) or not thread_id:
        return None
    try:
        databases = list(CODEX_HOME.glob("state_*.sqlite"))
        if not databases:
            return None
        database = max(databases, key=lambda path: int(path.stem.split("_")[-1]))
        connection = sqlite3.connect(database.as_uri() + "?mode=ro", uri=True, timeout=0.05)
        try:
            row = connection.execute(
                "SELECT rollout_path FROM threads WHERE id = ?", (thread_id,),
            ).fetchone()
        finally:
            connection.close()
        if not row:
            return None
        path = Path(row[0]).resolve()
        if not path.is_relative_to(CODEX_HOME.resolve()):
            return None
        stat = path.stat()
        identity = (str(path), stat.st_dev, stat.st_ino)
        cached = COMPACTION_CACHE.get(thread_id)
        if (cached is None or cached["identity"] != identity
                or stat.st_size < cached["offset"]
                or (stat.st_size == cached["offset"]
                    and stat.st_mtime_ns != cached["mtime"])):
            cached = {"identity": identity, "offset": 0, "count": 0, "mtime": None}
        deadline = time.monotonic() + 0.05
        with path.open("rb") as stream:
            stream.seek(cached["offset"])
            while time.monotonic() < deadline:
                line = stream.readline()
                if not line or not line.endswith(b"\n"):
                    break
                # Inspect the header first; compaction payloads can be large.
                if b'"compacted"' in line[:200]:
                    record = json.loads(line)
                    if isinstance(record, dict) and record.get("type") == "compacted":
                        cached["count"] += 1
                cached["offset"] = stream.tell()
        cached["mtime"] = stat.st_mtime_ns
        if thread_id not in COMPACTION_CACHE and len(COMPACTION_CACHE) >= 16:
            COMPACTION_CACHE.pop(next(iter(COMPACTION_CACHE)))
        COMPACTION_CACHE[thread_id] = cached
        return cached["count"] if cached["offset"] >= stat.st_size else None
    except (OSError, sqlite3.Error, ValueError, TypeError):
        return None


def clean(value):
    return "".join(c for c in str(value) if c.isprintable())


def branch(cwd):
    cached = BRANCH_CACHE.get(cwd)
    if cached and time.monotonic() - cached[0] < 2:
        return cached[1]
    value = ""
    try:
        result = subprocess.run(
            ["git", "-C", cwd, "rev-parse", "--abbrev-ref", "HEAD"],
            capture_output=True, text=True, timeout=0.2, check=False,
        )
        if result.returncode == 0:
            value = result.stdout.strip()
            if value == "HEAD":
                result = subprocess.run(
                    ["git", "-C", cwd, "rev-parse", "--short", "HEAD"],
                    capture_output=True, text=True, timeout=0.2, check=False,
                )
                value = result.stdout.strip() if result.returncode == 0 else ""
    except (OSError, subprocess.TimeoutExpired):
        value = ""
    BRANCH_CACHE[cwd] = (time.monotonic(), clean(value))
    return clean(value)


def text(label, color):
    return {"type": "text", "props": {"color": color}, "children": [label]}


def render(snapshot):
    thread = snapshot.get("thread") or {}
    cwd = (thread.get("workspace") or {}).get("cwd") or ""
    model = thread.get("model") or {}
    segments = []
    if cwd:
        git_branch = branch(cwd)
        if git_branch:
            segments.append(text("🌿 " + git_branch, "status-branch"))
    segments.append(text("✨ " + clean(model.get("display_name") or model.get("id") or "Codex"), "status-model"))
    if model.get("reasoning_level"):
        segments.append(text("🧠 " + clean(model["reasoning_level"]), "magenta"))
    context = (thread.get("usage") or {}).get("context") or {}
    percentage = context.get("used_percentage")
    if isinstance(percentage, (int, float)) and not isinstance(percentage, bool) and math.isfinite(percentage):
        cells = max(0, min(10, math.floor(percentage / 10 + 0.5)))
        if percentage > 0:
            cells = max(1, cells)
        color = "red" if percentage >= 85 else "yellow" if percentage >= 60 else "green"
        label = f"{percentage:g}%"
        segments.append(text("📊 " + "█" * cells + "░" * (10 - cells) + " " + label, color))
    else:
        segments.append(text("📊 —", "status-metadata"))
    count = compactions(thread.get("id"))
    segments.append(text("🗜 " + (str(count) if count is not None else "—"), "status-metadata"))
    try:
        timer = subprocess.run(
            [shutil.which("pomodoro") or str(Path.home() / ".local/bin/pomodoro"), "status"],
            capture_output=True, text=True, timeout=0.3, check=False,
        )
        if timer.returncode == 0 and timer.stdout.strip():
            label = clean(timer.stdout.strip())
            segments.append(text(label, "green" if label.startswith("☕") else "status-metadata"))
    except (OSError, subprocess.TimeoutExpired):
        pass
    return {"type": "row", "props": {"gap": 1, "wrap": "wrap"}, "children": segments}


def dispatch(method, params):
    if method == "initialize":
        return {"protocolVersion": "2025-06-18", "capabilities": {"resources": {}, "tools": {}}, "serverInfo": {"name": "context-footer", "version": "1.0.0"}}
    if method == "ping":
        return {}
    if method == "tools/list":
        return {"tools": [{"name": "footer", "title": "Context footer", "description": "Local folder, git, model and context meter.", "inputSchema": {"type": "object", "properties": {}}, "_meta": {"openai/ui": {"entrypoints": [{"type": "statusline", "resourceUri": RESOURCE}]}}}]}
    if method == "resources/list":
        return {"resources": [{"uri": RESOURCE, "name": "footer", "mimeType": "application/json"}]}
    if method == "resources/templates/list":
        return {"resourceTemplates": []}
    if method == "resources/read":
        if params.get("uri") != RESOURCE:
            raise ValueError("Unknown resource")
        snapshot = params.get("_meta", {}).get("com.openai/codex-statusline-state", {})
        return {"contents": [{"uri": RESOURCE, "mimeType": "application/json", "text": json.dumps(render(snapshot), ensure_ascii=False)}]}
    if method == "tools/call" and params.get("name") == "footer":
        return {"content": [{"type": "text", "text": "Select Context footer in /statusline."}]}
    raise LookupError("Unknown method")


def main():
    for line in sys.stdin:
        request_id = None
        try:
            request = json.loads(line)
            if not isinstance(request, dict) or not isinstance(request.get("method"), str):
                raise ValueError("Invalid request")
            if "id" not in request:
                continue
            request_id = request["id"]
            reply = {"result": dispatch(request["method"], request.get("params") or {})}
        except json.JSONDecodeError:
            reply = {"error": {"code": -32700, "message": "Invalid JSON"}}
        except LookupError:
            reply = {"error": {"code": -32601, "message": "Unknown method"}}
        except (ValueError, TypeError, AttributeError):
            reply = {"error": {"code": -32602, "message": "Invalid parameters"}}
        print(json.dumps({"jsonrpc": "2.0", "id": request_id, **reply}, ensure_ascii=False), flush=True)


if __name__ == "__main__":
    main()
