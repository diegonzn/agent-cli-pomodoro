# Native macOS UI checks

Use the installed app for normal window navigation and an isolated timer fixture
for time-sensitive states. This lets you inspect a break or an alarm without
resetting or pausing the running Pomodoro.

## Opening and inspecting the app

1. Build and install from the checkout with `python3 install-pomodoro.py`.
2. Open the compact panel with `pomodoro activity`. Use its expand button to
   check the desktop window.
3. With Accessibility permission, use Accessibility Inspector or
   `AXUIElementCreateApplication` for the app's process. Inspect its window
   tree and find a control by role and accessible label. Use `AXPress` for
   buttons and segmented controls. Check the resulting labels and enabled
   states. Keep navigation scoped to the Pomodoro windows.
4. Capture only the window under review with `screencapture -x -l WINDOW_ID output.png`.
   The window number and bounds are available through `CGWindowListCopyWindowInfo`.
   Use the capture for typography and layout, and accessibility for behavior.

## Previewing the native reminder

From a checkout with the app installed, this opens the real notifier with a
synthetic ten-minute break. The notifier may post its normal macOS notification.
The preview has its own state and notice files and does not play an alarm.

```bash
preview_dir=$(mktemp -d "${TMPDIR:-/tmp}/pomodoro-reminder.XXXXXX")
python3 - "$preview_dir" <<'PY'
import json
from pathlib import Path
import sys
import time

directory = Path(sys.argv[1])
(directory / "state.json").write_text(json.dumps({
    "phase": "break", "deadline": time.time() + 600,
    "paused": None, "completed": 1, "mode": 50
}))
(directory / "state.notice").write_text("reminder-preview")
PY
notifier_app=$(cat "$HOME/.local/share/pomodoro/notifier-app")
open -n -a "$notifier_app" --args \
  'Time for a break (10 min).' "$preview_dir/state.alarm-stop" \
  "$preview_dir/state.notice" reminder-preview continue \
  "$HOME/.local/bin/pomodoro" "$preview_dir/state.json"
```

Dismiss the preview with **Close reminder**. Removing its notice file also
makes that preview instance exit.

## Checking inline break behavior

The compact panel owns a lock while visible. When focus ends, the timer checks
that lock before choosing between the inline break and the native reminder.
When a break ends, it asks the closed panel to open and uses the reminder
if the request is not acknowledged. Cover these routes with the timer unit tests
(`python3 -m unittest discover -s tests -v`). In the installed app, verify the
lock is held after opening the panel and released after closing it. The explicit
**Test alarm** command still opens the reminder.

For a visual check without disturbing a running timer, create a temporary app
that initializes `ActivityPanelController` with a temporary state directory,
an empty activity report, and a `TimerPanelStore` with a break snapshot. Give
the preview a no-op report command and keep its timer actions in memory. Call
`showPanel()` and check the countdown, the **Stop alarm** action while
`alarmActive` is true, and that dashboard metrics are absent from the visible
window and accessibility tree. Switch to a ready snapshot with `breakFinished`
set to check **Start focus** and **View activity**. This is a synthetic state, separate from the routing tests
and installed window checks.
