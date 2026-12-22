#!/bin/bash
# Copyright (C) 2026 Diego Nunez Necochea (diegon)
# SPDX-License-Identifier: GPL-3.0-only
# Claude Code status line: dir, model, effort, context bar.
# Input: JSON on stdin. Never errors on missing fields.

input=$(cat 2>/dev/null || true)

get() {
  # $1 = jq path (e.g. .model.display_name); prints value or nothing
  if command -v jq >/dev/null 2>&1; then
    printf '%s' "$input" | jq -r "$1 // empty" 2>/dev/null
  elif command -v python3 >/dev/null 2>&1; then
    printf '%s' "$input" | python3 -I -c '
import sys, json
try:
    v = json.load(sys.stdin)
    for k in sys.argv[1].strip(".").split("."):
        v = v[k]
    if v is not None and not isinstance(v, (dict, list)):
        print(v)
except Exception:
    pass
' "$1" 2>/dev/null
  fi
}

cwd=$(get .workspace.current_dir)
[ -z "$cwd" ] && cwd=$(get .cwd)
[ -z "$cwd" ] && cwd=$PWD
dir=$(basename "$cwd")

# Git branch (short SHA when detached); empty outside a repository
branch=""
if command -v git >/dev/null 2>&1; then
  branch=$(git --no-optional-locks -C "$cwd" symbolic-ref --quiet --short HEAD 2>/dev/null)
  [ -z "$branch" ] && branch=$(git --no-optional-locks -C "$cwd" rev-parse --short HEAD 2>/dev/null)
fi

model=$(get .model.display_name)
effort=$(get .effort.level)
pct_raw=$(get .context_window.used_percentage)

# Integer percentage, clamped 0-100; empty/invalid -> 0
pct=$(printf '%.0f' "${pct_raw:-0}" 2>/dev/null || echo 0)
case "$pct" in ''|*[!0-9]*) pct=0 ;; esac
[ "$pct" -gt 100 ] && pct=100

# Compactions in this session: boundary records in the transcript.
# Quotes inside message content are escaped, so only real records match.
transcript=$(get .transcript_path)
compactions=0
if [ -n "$transcript" ] && [ -r "$transcript" ]; then
  compactions=$(grep -c -F '"type":"system","subtype":"compact_boundary"' "$transcript" 2>/dev/null)
  case "$compactions" in ''|*[!0-9]*) compactions=0 ;; esac
fi

width=10
filled=$(( (pct * width + 50) / 100 ))
[ "$pct" -gt 0 ] && [ "$filled" -eq 0 ] && filled=1
bar=""
i=0
while [ "$i" -lt "$width" ]; do
  if [ "$i" -lt "$filled" ]; then bar="${bar}█"; else bar="${bar}░"; fi
  i=$((i + 1))
done

if [ "$pct" -ge 85 ]; then color='\033[31m'
elif [ "$pct" -ge 60 ]; then color='\033[33m'
else color='\033[32m'
fi
dim='\033[2m'
rst='\033[0m'

out="${dim}📁${rst} ${dir}"
[ -n "$branch" ] && out="${out}  ${dim}🌿${rst} ${branch}"
[ -n "$model" ] && out="${out}  ${dim}✨${rst} ${model}"
[ -n "$effort" ] && out="${out}  ${dim}🧠${rst} ${effort}"
out="${out}  ${dim}📊${rst} ${color}${bar}${rst} ${pct}%"
out="${out}  ${dim}🗜${rst} ${compactions}"

timer_command=$(command -v pomodoro || true)
[ -z "$timer_command" ] && timer_command="$HOME/.local/bin/pomodoro"
if [ -x "$timer_command" ]; then
  timer=$("$timer_command" status 2>/dev/null)
  [ -n "$timer" ] && out="${out}  ${timer}"
fi

printf '%b\n' "$out"
