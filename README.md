# 🍅 Agent CLI Pomodoro

Agent CLI Pomodoro helps you build more productive work habits while coding with AI agents. Set aside time for focused work, track your focus sessions and CLI activity across projects, and take regular breaks so you can come back ready to focus again. The timer and activity dashboard live in your macOS menu bar.

[Download for macOS](https://github.com/diegonzn/agent-cli-pomodoro/releases/download/v1.1.0/Agent-CLI-Pomodoro-1.0.0-universal.dmg) · [Installation](#installation) · [Explore the dashboard](#activity-dashboard) · [Terminal integrations](#terminal-integrations)

<img src="demo/activity-panel.png" alt="Compact macOS panel showing a running focus timer and seven days of activity" width="340"> <img src="demo/break-panel.png" alt="Break view showing a sleepy coffee cup and the remaining break time" width="340">

*The menu bar panel during focus and during a break.*

<img src="demo/shared-terminal-timer.png" alt="Codex and Claude Code showing the same 09:54 break countdown and 2/4 cycle count" width="684">

*One timer across the macOS menu bar and your coding CLIs. Codex and Claude Code show the same countdown here. Antigravity CLI shares it, too.*

- **Focus from the menu bar.** Run 25/5 or 50/10 sessions, pause and resume, and take a 30-minute break after every four completed focus intervals.
- **See your activity.** Explore Today, 7 days, or 30 days in the compact panel or desktop dashboard. Filter by project and agent, and see your busiest hours.
- **Take a quiet break.** The timer starts your break automatically and prompts you when it is time to return.
- **Keep the timer in your terminal.** Optional statuslines for Codex, Claude Code, and Antigravity CLI share the same clock.

## Installation

[Download v1.1.0 for macOS (.dmg)](https://github.com/diegonzn/agent-cli-pomodoro/releases/download/v1.1.0/Agent-CLI-Pomodoro-1.0.0-universal.dmg) · [Standalone installer (.pkg)](https://github.com/diegonzn/agent-cli-pomodoro/releases/download/v1.1.0/Agent-CLI-Pomodoro-1.0.0-universal.pkg) · [Release notes](https://github.com/diegonzn/agent-cli-pomodoro/releases/tag/v1.1.0)

Supports Intel and Apple Silicon. Requires macOS Ventura or later and Python 3.11 or later. The v1.1.0 installers are not Developer ID signed or notarized.

1. Open the `.dmg` and drag **Agent CLI Pomodoro** into **Applications**.
2. Open the app, click **Install Pomodoro**, and follow the macOS installer.
3. Click the tomato in the menu bar to start a focus session.

The installer sets up the shared timer and statuslines for any supported CLIs it detects. Open a new terminal session to see the statusline.

<details>
<summary>Install from source or build the installer</summary>

From a local checkout with Xcode Command Line Tools and Python 3.11+, run `python3 install-pomodoro.py`. For a custom Codex configuration directory, set `CODEX_HOME` or pass `--codex-home /path/to/config-directory`.

To build universal macOS installers for Intel and Apple Silicon:

```bash
python3 -m pip install -r packaging/requirements.txt
python3 packaging/build_pkg.py
```

The `.dmg` and standalone `.pkg` are written to `dist/`. Local builds are not notarized. If your shell cannot find `pomodoro`, add `~/.local/bin` to your `PATH`.

</details>

## Activity dashboard

Click the tomato in the menu bar, choose **25/5** or **50/10**, and click **Start**. Use the expand button for the desktop view. If the panel is open when focus ends, it switches to the break countdown. If it is closed, a native reminder opens. Choose **Start focus** when you are ready for another session.

The dashboard offers today, seven-day, and thirty-day views, project and agent
filters, daily focus charts, and a map of the busiest hours.
It reads local Codex, Claude Code, and Antigravity CLI input histories. Completed
Codex turn timestamps supply the runtime and parallel-session metrics.
Focus totals come from the shared timer and cover all projects and agents.
Reopen the dashboard to refresh the data. The generated page and incremental
cache contain timestamps, project paths, session identifiers and durations,
without prompt or response content. They stay under `~/.local/share/pomodoro/`.

Use `pomodoro activity --browser` to open the responsive HTML report in a browser,
or `pomodoro activity --no-open` to generate it without opening a window.

Agent icons identify their respective tools and are read from installed macOS
apps when available. A locally supplied Codex icon can also be placed at
`~/.local/share/pomodoro/codex-agent-icon.png`. The project does not bundle
third-party application icons.

## Terminal integrations

The Codex statusline requires Codex CLI 0.171.0 or later. Run `pomodoro` for terminal controls and `pomodoro --help` for the command list.

```text
🌿 main  ✨ 6.3-Astra  🧠 high  📊 █░░░░░░░░░ 12%  🗜 0  🍅 32:15 · 2/4
```

| Icon | Meaning |
| --- | --- |
| 📁 | Current working folder (Claude Code and Antigravity). |
| 🌿 | Active Git branch, or short commit SHA when HEAD is detached. |
| ✨ | Active model. |
| 🧠 | Reasoning effort, when reported by the CLI. |
| 📊 | Percentage of the context window currently used. The bar is 🟢 green below 60%, 🟡 yellow from 60%, and 🔴 red from 85%. |
| 🗜 | Recorded conversation compactions. Availability depends on the CLI and its transcript format. |
| 🍅 | Remaining focus time and current Pomodoro (for example, `2/4`). |
| ☕ | Remaining break time after a completed Pomodoro. |
| ⏸ | The shared timer is paused. |

**Why compactions matter:** Compaction summarizes earlier conversation history to free context space. Important details or constraints can be lost in the process, even when context usage drops. Watching both 📊 and 🗜 helps you decide when to hand off a task or start a fresh agent session.

### Terminal demo

![Terminal demo showing Codex and Claude Code sharing a Pomodoro timer](demo/pomodoro_demo.gif)

<img src="tomato-alarm.png" alt="Original exploding tomato illustration" width="112">

## 📁 Source files

| File | Purpose |
| --- | --- |
| `pomodoro.py` | Shared timer, commands, menu, and alarm |
| `activity.py` | Local CLI history collection and report generation |
| `activity-template.html` | Interactive activity dashboard |
| `PomodoroNotifier.swift` | Native notification application and alarm panel |
| `PomodoroMenuBar.swift` | macOS menu bar item showing countdown, daily history, and quick controls |
| `ActivityPanelController.swift` | Native activity panel, desktop window, and report refresh |
| `TimerPanelControls.swift` | Native timer controls and live timer state |
| `ActivityReport.swift` | Decoded activity report and derived statistics |
| `ActivityDashboard.swift` | Dashboard layout, project and agent filters, and rankings |
| `ActivityCharts.swift` | Focus charts, hourly activity, and metric cards |
| `tomato-alarm.png`, `tomato-alarm.icns` | Original artwork kept in the repository |
| `tomato-focus.png`, `tomato-focus.icns` | Determined tomato for the browser report and macOS apps |
| `tomato-menubar.png` | Template silhouette for the monochrome menu bar icon |
| `statusline-command.sh` | Claude Code and agy statusline adapter |
| `context-footer.py` | Codex MCP statusline provider |
| `install-pomodoro.py` | macOS installer |

The timer stores its state and daily history under `~/.local/share/pomodoro/` and can continue while the CLI sessions are closed. Completed cycles reset automatically at the start of a new local day while keeping your preferred mode and daily history.

## 🧪 Development checks

See [native macOS UI checks](docs/native-macos-checks.md) for window and reminder previews.

Run the timer and history tests, then the native statistics checks:

```bash
python3 -m unittest discover -s tests -v
swiftc ActivityReport.swift tests/ActivityStatisticsTests.swift -o /tmp/pomodoro-statistics-tests
/tmp/pomodoro-statistics-tests
```

## 📜 Author and license

Copyright © 2026 **[Diego Nunez Necochea](https://diegonu.com) (diegon)**.

Licensed under the [GNU General Public License, version 3](LICENSE). See [COPYRIGHT](COPYRIGHT) for the project copyright notice. You may use, modify, and distribute the software under the terms of the GPLv3.

The background agent and native macOS notification application have distinct, stable identifiers in the repository's GitHub namespace: `io.github.diegonzn.agent-cli-pomodoro.timer` and `io.github.diegonzn.agent-cli-pomodoro.notifier`.
