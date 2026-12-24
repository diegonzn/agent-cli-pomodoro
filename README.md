# 🍅 Agent CLI Pomodoro

A native macOS focus timer and local activity dashboard for people who work with coding agents. Start a Pomodoro from the menu bar, then see when you focused and how your CLI activity changed across projects and agents.

[Install from source](#installation) · [Explore the dashboard](#activity-dashboard) · [Terminal integrations](#terminal-integrations)

<img src="demo/activity-panel.png" alt="Compact macOS menu bar panel showing a running focus timer and seven days of activity" width="440">

*The menu bar panel with example activity.*

- **Focus from the menu bar.** Run 25/5 or 50/10 sessions, pause and resume, and take a 30-minute break after every four completed focus intervals.
- **See your activity.** Explore Today, 7 days, or 30 days in the compact panel or desktop dashboard. Filter by project and agent, and see your busiest hours.
- **Take a quiet break.** The timer starts your break automatically and prompts you when it is time to return.
- **Keep the timer in your terminal.** Optional statuslines for Codex, Claude Code, and Antigravity CLI share the same clock.

## 🧰 Requirements

- macOS Ventura or later.
- Python 3.11 or later.
- Swift and Xcode Command Line Tools to install from source or build the package.
- Claude Code, Codex, and Antigravity CLI integrations are optional.
- The custom Codex statusline requires [Codex CLI 0.171.0](https://github.com/openai/codex/releases/tag/rust-v0.171.0) or later. Verified with Codex CLI 0.180.0. Claude Code and Antigravity CLI use their own statusline integration.

## Installation

Clone the repository and run the installer:

```bash
git clone https://github.com/diegonzn/agent-cli-pomodoro.git
cd agent-cli-pomodoro
python3 install-pomodoro.py
```

The installer builds the native app with its built-in reminder, installs the shared timer, configures detected CLIs, and registers a macOS background agent. Existing settings are backed up before changes. For a custom Codex configuration directory, use the `CODEX_HOME` environment variable or pass `--codex-home /path/to/config-directory` (repeatable).

### Universal installer package

Install the DMG build dependency, then build unsigned Intel and Apple Silicon `.pkg` and drag-and-drop `.dmg` installers from source:

```bash
python3 -m pip install -r packaging/requirements.txt
python3 packaging/build_pkg.py
```

This creates `dist/Agent-CLI-Pomodoro-1.0.0-universal.pkg` and `dist/Agent-CLI-Pomodoro-1.0.0-universal.dmg`. The disk image contains Agent CLI Pomodoro and an Applications shortcut for a standard drag-and-drop install. The separate package installs the app in Applications, the CLI, and the background timer. The reminder is bundled inside the main app. The package requires Python 3.11 or later but includes prebuilt universal apps, so Xcode is not needed on the target Mac. Public distribution requires Developer ID signing and notarization.

After dragging Agent CLI Pomodoro to Applications, open it to start a guided setup. Choose **Install Pomodoro** to open the standard macOS installer, which configures the timer, notifier, background services, and detected CLI integrations. The setup checks for Python 3.11 or later and links to its macOS installer when it is missing; no Terminal commands are needed.

Ensure `~/.local/bin` is on your shell's `PATH`:

```bash
export PATH="$HOME/.local/bin:$PATH"
```

Open a new session in each CLI to load the statusline configured by the installer. If a supported Codex version shows a different footer, run `/statusline` and select **Context footer** from the provider picker. Allow notifications for Pomodoro in System Settings when prompted.

The installer connects supported CLI tools it detects, including installations
managed by NVM. If you install another supported CLI later, run the installer
again to configure its statusline.

## 🍅 Usage

Click the Pomodoro icon in the macOS menu bar, choose **25/5** or **50/10**, then click **Start**. The timer starts your break when focus ends. When the break finishes, choose **Start focus** whenever you are ready.

Run `pomodoro` in a terminal to open the interactive CLI controls, or use these commands directly.

| Command | Action |
| --- | --- |
| `pomodoro menu` | Open the interactive controls |
| `pomodoro start` | Start a focus session or resume a paused interval |
| `pomodoro pause` | Pause the current interval |
| `pomodoro resume` | Resume the current interval |
| `pomodoro classic` | Select 25/5 mode |
| `pomodoro extended` | Select 50/10 mode |
| `pomodoro silence` | Silence the current alarm |
| `pomodoro sound` | Test the alarm, notification and panel |
| `pomodoro status` | Read the shared timer status |
| `pomodoro history` | Show completed Pomodoros per day (`--days N` to adjust the range) |
| `pomodoro activity` | Open the interactive activity dashboard |
| `pomodoro reset` | Reset the timer and cycle count |

A mode change during an active interval takes effect with the next Pomodoro.

## Activity dashboard

Choose **Activity dashboard** from the macOS menu bar or run `pomodoro activity`.
The dashboard opens in a compact native macOS panel at the upper-right corner of the
active screen. Click the menu bar item to open or close it. The panel includes the
live timer, today's completed count, and start/pause/resume and reset controls.
Session mode choices appear when the timer is ready, and the stop-alarm action
appears while an alarm is active. Right-click the menu bar item to access the original menu, and use the
expand button for the desktop dashboard.
When a focus interval ends with the compact panel open, the tomato briefly
bursts into particles before the quiet countdown and sleepy coffee cup appear.
With Reduce Motion enabled, the countdown appears directly. If the panel is closed, the
native break reminder opens. At the end of a break, the panel opens automatically
with the determined tomato and **Start focus**. Choose **View activity** to
return to the dashboard. The native reminder serves as a fallback.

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

![Agent CLI Pomodoro demo showing the shared statusline and native alarm](demo/pomodoro_demo.gif)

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
