# Copyright (C) 2026 Diego Nunez Necochea (diegon)
# SPDX-License-Identifier: GPL-3.0-only
"""Install the shared timer and configure available CLI statuslines on macOS."""
import argparse
import json
import hashlib
import os
from pathlib import Path
import plistlib
import re
import shlex
import shutil
import subprocess
import sys
import tempfile
import time
import tomllib

SOURCE = Path(__file__).resolve().parent
PYTHON = str(Path(sys.executable).resolve())
LABEL = "io.github.diegonzn.agent-cli-pomodoro.timer"
MENUBAR_LABEL = "io.github.diegonzn.agent-cli-pomodoro.menubar"
NOTIFIER_ID = "io.github.diegonzn.agent-cli-pomodoro.notifier"
MENUBAR_ID = "io.github.diegonzn.agent-cli-pomodoro.menubar"
SERVER = "agent-cli-pomodoro"
INTERNAL_NOTIFIER = Path("Contents/Helpers/Pomodoro.app")
APP_NAME = "PomodoroBar.app"
MENUBAR_EXTRA_SOURCES = (
    "ActivityPanelController.swift",
    "ActivityReport.swift",
    "ActivityDashboard.swift",
    "ActivityCharts.swift",
    "TimerPanelControls.swift",
)


def write(target, content, mode=None):
    """Back up the original once and return whether the file changed."""
    target.parent.mkdir(parents=True, exist_ok=True)
    if target.exists():
        if target.read_bytes() == content:
            return False
        backup = target.with_name(target.name + ".bak-pomodoro")
        if not backup.exists():
            shutil.copy2(target, backup)
        if mode is None:
            mode = target.stat().st_mode & 0o777
    with tempfile.NamedTemporaryFile(dir=target.parent, delete=False) as stream:
        stream.write(content)
        temporary = Path(stream.name)
    temporary.chmod(mode or 0o600)
    temporary.replace(target)
    return True


def app_build_hash(source, icon, extra_resources=(), architectures=(), extra_sources=()):
    digest = hashlib.sha256(source.read_bytes() + icon.read_bytes())
    for additional_source in extra_sources:
        digest.update(b"\0source\0" + additional_source.name.encode() + b"\0")
        digest.update(additional_source.read_bytes())
    for resource in extra_resources:
        digest.update(resource.read_bytes())
    if architectures:
        digest.update(b"\0architectures\0")
        digest.update("\0".join(sorted(architectures)).encode())
    return digest.hexdigest()


def menubar_build_hash(build):
    digest = hashlib.sha256(bytes.fromhex(build))
    digest.update((SOURCE / "PomodoroNotifier.swift").read_bytes())
    digest.update(str(INTERNAL_NOTIFIER).encode())
    return digest.hexdigest()


def build_app_bundle(app, source, icon, bundle_id, display_name, executable_name,
                     allow_known_exec=False, extra_resources=(), architectures=(),
                     extra_sources=()):
    build = app_build_hash(source, icon, extra_resources, architectures, extra_sources)
    if bundle_id == MENUBAR_ID:
        build = menubar_build_hash(build)
    if app.exists():
        info = plistlib.loads((app / "Contents/Info.plist").read_bytes())
        known_app = (allow_known_exec
                     and info.get("CFBundleExecutable") == executable_name
                     and isinstance(info.get("PomodoroBuildHash"), str))
        if info.get("CFBundleIdentifier") != bundle_id and not known_app:
            raise SystemExit(f"A different app already exists at {app}")
        if info.get("CFBundleIdentifier") == bundle_id and info.get("PomodoroBuildHash") == build:
            return app, False
    app.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=app.parent) as directory:
        staging = Path(directory)
        candidate = staging / app.name
        contents = candidate / "Contents"
        binaries = contents / "MacOS"
        resources = contents / "Resources"
        binaries.mkdir(parents=True)
        resources.mkdir()
        shutil.copyfile(icon, resources / icon.name)
        for resource in extra_resources:
            shutil.copyfile(resource, resources / resource.name)
        info = {
            "CFBundleIdentifier": bundle_id,
            "CFBundleName": display_name,
            "CFBundleDisplayName": display_name,
            "CFBundleExecutable": executable_name,
            "CFBundlePackageType": "APPL",
            "CFBundleIconFile": icon.name,
            "CFBundleVersion": "1",
            "CFBundleShortVersionString": "1.0",
            "LSUIElement": True,
            "PomodoroBuildHash": build,
        }
        if bundle_id == MENUBAR_ID:
            info["CFBundleURLTypes"] = [{
                "CFBundleURLName": MENUBAR_ID,
                "CFBundleURLSchemes": ["agent-cli-pomodoro"],
            }]
        (contents / "Info.plist").write_bytes(plistlib.dumps(info))
        executable = binaries / executable_name
        source_paths = [str(source), *(str(path) for path in extra_sources)]
        if architectures:
            slices = []
            for architecture in architectures:
                slice_path = binaries / f"{executable_name}-{architecture}"
                subprocess.run([
                    "/usr/bin/xcrun", "swiftc",
                    "-module-cache-path", str(staging / f"module-cache-{architecture}"),
                    "-target", f"{architecture}-apple-macosx13.0",
                    *source_paths, "-o", str(slice_path),
                ], check=True)
                slices.append(str(slice_path))
            subprocess.run([
                "/usr/bin/xcrun", "lipo", "-create", *slices,
                "-output", str(executable),
            ], check=True)
            for slice_path in slices:
                Path(slice_path).unlink()
        else:
            subprocess.run([
                "/usr/bin/xcrun", "swiftc",
                "-module-cache-path", str(staging / "module-cache"),
                *source_paths, "-o", str(executable),
            ], check=True)
        if bundle_id == MENUBAR_ID:
            build_app_bundle(candidate / INTERNAL_NOTIFIER, SOURCE / "PomodoroNotifier.swift",
                             icon, NOTIFIER_ID, "Pomodoro", "PomodoroNotifier",
                             architectures=architectures)
        subprocess.run(["/usr/bin/codesign", "--force", "--sign", "-", str(candidate)], check=True)
        subprocess.run(["/usr/bin/codesign", "--verify", "--deep", "--strict", str(candidate)], check=True)
        previous = staging / "previous.app"
        if app.exists():
            app.rename(previous)
        try:
            candidate.rename(app)
        except OSError:
            if previous.exists():
                previous.rename(app)
            raise
    return app, True


def install_prebuilt_app_bundle(app, prebuilt, source, icon, bundle_id, executable_name,
                                extra_resources=(), allow_known_exec=False, architectures=(),
                                extra_sources=()):
    build = app_build_hash(source, icon, extra_resources, architectures, extra_sources)
    if bundle_id == MENUBAR_ID:
        build = menubar_build_hash(build)
        helper = prebuilt / INTERNAL_NOTIFIER / "Contents/MacOS/PomodoroNotifier"
        if not helper.is_file():
            raise SystemExit(f"Missing reminder in prebuilt app: {prebuilt}")
    try:
        info = plistlib.loads((prebuilt / "Contents/Info.plist").read_bytes())
    except (OSError, ValueError, plistlib.InvalidFileException) as error:
        raise SystemExit(f"Invalid prebuilt app bundle at {prebuilt}: {error}") from error
    if (info.get("CFBundleIdentifier") != bundle_id
            or info.get("CFBundleExecutable") != executable_name
            or info.get("PomodoroBuildHash") != build):
        raise SystemExit(f"Prebuilt app bundle does not match its source: {prebuilt}")
    if app.exists():
        try:
            current = plistlib.loads((app / "Contents/Info.plist").read_bytes())
        except (OSError, ValueError, plistlib.InvalidFileException) as error:
            raise SystemExit(f"Invalid existing app bundle at {app}: {error}") from error
        known_app = (allow_known_exec
                     and current.get("CFBundleExecutable") == executable_name
                     and isinstance(current.get("PomodoroBuildHash"), str))
        if current.get("CFBundleIdentifier") != bundle_id and not known_app:
            raise SystemExit(f"A different app already exists at {app}")
        if current.get("PomodoroBuildHash") == build:
            return app, False
    app.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=app.parent) as directory:
        candidate = Path(directory) / app.name
        shutil.copytree(prebuilt, candidate, copy_function=shutil.copy2)
        previous = Path(directory) / "previous.app"
        if app.exists():
            app.rename(previous)
        try:
            candidate.rename(app)
        except OSError:
            if previous.exists():
                previous.rename(app)
            raise
    return app, True


def install_menubar(home, prebuilt_apps=None, applications_dir=None):
    applications_dir = applications_dir or home / "Applications"
    app = applications_dir / APP_NAME
    source = SOURCE / "PomodoroMenuBar.swift"
    extra_sources = tuple(SOURCE / name for name in MENUBAR_EXTRA_SOURCES)
    icon = SOURCE / "tomato-focus.icns"
    extra_resources = (SOURCE / "tomato-menubar.png",)
    if prebuilt_apps is not None:
        return install_prebuilt_app_bundle(
            app, prebuilt_apps / APP_NAME, source, icon, MENUBAR_ID,
            "PomodoroMenuBar", extra_resources=extra_resources,
            architectures=("arm64", "x86_64"),
            extra_sources=extra_sources,
        )
    return build_app_bundle(
        app, source, icon, MENUBAR_ID, "Agent CLI Pomodoro", "PomodoroMenuBar",
        extra_resources=extra_resources, extra_sources=extra_sources,
    )


def update_table(text, table, values):
    """Change selected TOML keys, validating that unrelated settings are preserved."""
    expected = tomllib.loads(text)
    current = expected
    for part in table.split("."):
        current = current.setdefault(part, {})
    pending = {key: value for key, value in values.items() if current.get(key) != value}
    if not pending:
        return text
    current.update(values)
    header = re.search(r"(?m)^\s*\[" + re.escape(table) + r"\][ \t]*(?:#.*)?$", text)
    if header is None:
        result = text.rstrip() + f"\n\n[{table}]\n" + "".join(
            f"{key} = {toml_value(value)}\n" for key, value in pending.items())
    else:
        start = header.end()
        next_header = re.search(r"(?m)^\s*\[", text[start:])
        end = start + next_header.start() if next_header else len(text)
        lines = text[start:end].splitlines(keepends=True)
        for key, value in pending.items():
            replacement = f"{key} = {toml_value(value)}\n"
            for index, line in enumerate(lines):
                if not re.match(r"^\s*" + re.escape(key) + r"\s*=", line):
                    continue
                # An existing array can span multiple lines.
                stop = index + 1
                while True:
                    try:
                        tomllib.loads("".join(lines[index:stop]))
                        break
                    except tomllib.TOMLDecodeError:
                        if stop == len(lines):
                            raise
                        stop += 1
                lines[index:stop] = [replacement]
                break
            else:
                lines.insert(0, "\n" + replacement)
        body = "".join(lines)
        result = text[:start] + "\n" + body.lstrip("\n") + "\n" + text[end:]
    if tomllib.loads(result) != expected:
        raise ValueError(f"Could not safely update TOML table [{table}]")
    return result


def toml_value(value):
    if isinstance(value, dict):
        return "{ " + ", ".join(f"{key} = {toml_value(item)}" for key, item in value.items()) + " }"
    return json.dumps(value, ensure_ascii=False)


def codex_config(profile):
    path = profile / "config.toml"
    original = path.read_text() if path.exists() else ""
    config = tomllib.loads(original)
    target = profile / "statusline/context-footer.py"
    # Preserve an earlier installation of our provider if it already points to this file.
    previous = config.get("mcp_servers", {}).get("context-footer", {})
    server = "context-footer" if str(target) in previous.get("args", []) else SERVER
    updated = update_table(original, "features", {"tui_extensions_statusline": True})
    updated = update_table(updated, f"mcp_servers.{server}", {"command": PYTHON, "args": ["-u", str(target)]})
    updated = update_table(updated, "tui", {
        "status_line_provider": {"server": server, "tool": "footer"},
        "status_line_use_colors": True,
    })
    return path, updated, target


def cli_is_installed(home, command):
    if shutil.which(command):
        return True
    # Package installation runs outside the user's interactive shell, so npm
    # executables installed by NVM may not be present on PATH.
    return any(path.is_file() and os.access(path, os.X_OK)
               for path in home.glob(f".nvm/versions/node/*/bin/{command}"))


def discover_codex(home, explicit):
    profiles = set(explicit)
    active_home = os.environ.get("CODEX_HOME")
    if active_home:
        profiles.add(Path(active_home).expanduser())
    default = home / ".codex"
    if default.exists() or cli_is_installed(home, "codex"):
        profiles.add(default)
    # Upgrade already integrated profiles without requiring their names in the installer.
    for path in home.glob(".codex-*/config.toml"):
        try:
            config = tomllib.loads(path.read_text())
            provider = config.get("tui", {}).get("status_line_provider")
            target = str(path.parent / "statusline/context-footer.py")
            servers = config.get("mcp_servers", {})
            if isinstance(provider, dict) and target in servers.get(provider.get("server"), {}).get("args", []):
                profiles.add(path.parent)
        except (OSError, ValueError):
            continue
    return sorted(profile.expanduser().resolve() for profile in profiles)


def shell_config(path, shell_footer, cli):
    settings = json.loads(path.read_text()) if path.exists() else {}
    previous = settings.get("statusLine")
    statusline = dict(previous) if isinstance(previous, dict) else {}
    statusline.update(type="command", command=f"bash {shlex.quote(str(shell_footer))}")
    if cli == "claude":
        statusline["refreshInterval"] = 1
    else:
        statusline["enabled"] = True
    settings["statusLine"] = statusline
    return (json.dumps(settings, ensure_ascii=False, indent=2) + "\n").encode()


def install(home, codex_homes=(), prebuilt_apps=None, applications_dir=None):
    executable = home / ".local/bin/pomodoro"
    shell_footer = home / ".local/share/pomodoro/statusline-command.sh"
    claude_settings = home / ".claude/settings.json"
    agy_settings = home / ".gemini/antigravity-cli/settings.json"
    # Validate all planned configuration changes before modifying installation files.
    configs = [codex_config(profile) for profile in discover_codex(home, codex_homes)]
    shell_configs = [(path, shell_config(path, shell_footer, cli))
                     for path, cli in ((claude_settings, "claude"), (agy_settings, "agy"))
                     if path.parent.exists() or cli_is_installed(home, cli)]

    menubar_app, menubar_updated = install_menubar(home, prebuilt_apps, applications_dir)
    timer_source = (SOURCE / "pomodoro.py").read_text()
    timer_source = re.sub(r"^#!.*\n", f"#!{PYTHON}\n", timer_source, count=1)
    write(executable, timer_source.encode(), 0o755)
    for name in ("activity.py", "activity-template.html", "tomato-focus.png"):
        write(home / ".local/share/pomodoro" / name, (SOURCE / name).read_bytes())
    write(home / ".local/share/pomodoro/codex-profiles.json",
          json.dumps([str(path.parent) for path, _, _ in configs]).encode(), 0o600)
    write(home / ".local/share/pomodoro/tomato-focus.icns",
          (SOURCE / "tomato-focus.icns").read_bytes(), 0o644)
    write(shell_footer, (SOURCE / "statusline-command.sh").read_bytes())
    for path, config, target in configs:
        write(target, (SOURCE / "context-footer.py").read_bytes())
        write(path, config.encode())
    for path, config in shell_configs:
        write(path, config)
    agent = home / "Library/LaunchAgents" / f"{LABEL}.plist"
    write(agent, plistlib.dumps({
        "Label": LABEL,
        "ProgramArguments": [PYTHON, str(executable), "tick"],
        "StartInterval": 5,
        "RunAtLoad": True,
    }))
    state_path = home / ".local/share/pomodoro/state.json"
    menubar_agent = home / "Library/LaunchAgents" / f"{MENUBAR_LABEL}.plist"
    menubar_agent_updated = write(menubar_agent, plistlib.dumps({
        "Label": MENUBAR_LABEL,
        "ProgramArguments": [
            str(menubar_app / "Contents/MacOS/PomodoroMenuBar"),
            str(executable),
            str(state_path),
        ],
        "RunAtLoad": True,
    }))
    menubar_info = plistlib.loads((menubar_app / "Contents/Info.plist").read_bytes())
    installation_updated = write(state_path.with_name("menubar-build"),
                                 menubar_info["PomodoroBuildHash"].encode())
    write(state_path.with_name("notifier-app"), os.fsencode(menubar_app / INTERNAL_NOTIFIER))
    return agent, menubar_agent, menubar_updated or menubar_agent_updated or installation_updated


def activate_agent(agent, home):
    """Replace earlier agents that execute this same timer; preserve its state."""
    domain = f"gui/{os.getuid()}"
    service = f"{domain}/{LABEL}"
    executable = str(home / ".local/bin/pomodoro")
    migrated = []
    try:
        for path in agent.parent.glob("*.plist"):
            if path == agent:
                continue
            try:
                settings = plistlib.loads(path.read_bytes())
                label = settings.get("Label")
                args = settings.get("ProgramArguments", [])
            except (OSError, ValueError, plistlib.InvalidFileException):
                continue
            if not label or label == LABEL or args[1:] != [executable, "tick"]:
                continue
            old_service = f"{domain}/{label}"
            loaded = subprocess.run(["launchctl", "print", old_service], capture_output=True).returncode == 0
            if loaded:
                subprocess.run(["launchctl", "bootout", old_service], check=True)
            backup = path.with_suffix(".plist.bak-pomodoro")
            migrated.append((path, backup, loaded))
            path.rename(backup)
        if subprocess.run(["launchctl", "print", service], capture_output=True).returncode:
            subprocess.run(["launchctl", "bootstrap", domain, str(agent)], check=True)
    except (OSError, subprocess.CalledProcessError):
        for path, backup, loaded in reversed(migrated):
            if backup.exists():
                backup.rename(path)
            if loaded:
                subprocess.run(["launchctl", "bootstrap", domain, str(path)], check=False)
        raise


def activate_menubar(menubar_agent, updated):
    domain = f"gui/{os.getuid()}"
    service = f"{domain}/{MENUBAR_LABEL}"
    loaded = subprocess.run(["launchctl", "print", service], capture_output=True).returncode == 0
    if loaded and updated:
        subprocess.run(["launchctl", "bootout", service], check=True)
        loaded = False
    if not loaded:
        # launchd can still be removing the previous job immediately after bootout.
        command = ["launchctl", "bootstrap", domain, str(menubar_agent)]
        for delay in (0, 0.5, 1, 2):
            if delay:
                time.sleep(delay)
            result = subprocess.run(command, capture_output=True, text=True)
            if result.returncode == 0:
                return
            if subprocess.run(["launchctl", "print", service], capture_output=True).returncode == 0:
                return
        raise subprocess.CalledProcessError(result.returncode, command,
                                            output=result.stdout, stderr=result.stderr)


def retire_legacy_apps(home, active_app):
    applications = home / "Applications"
    backups = home / ".local/share/pomodoro/previous-apps"
    for path, bundle_id, executable in (
        (applications / "Pomodoro.app", NOTIFIER_ID, "PomodoroNotifier"),
        (applications / APP_NAME, MENUBAR_ID, "PomodoroMenuBar"),
    ):
        if path == active_app or path.is_symlink():
            continue
        try:
            info = plistlib.loads((path / "Contents/Info.plist").read_bytes())
        except (OSError, ValueError, plistlib.InvalidFileException):
            continue
        if (info.get("CFBundleIdentifier") != bundle_id
                or info.get("CFBundleExecutable") != executable
                or not isinstance(info.get("PomodoroBuildHash"), str)):
            continue
        backups.mkdir(parents=True, exist_ok=True)
        backup = Path(tempfile.mkdtemp(dir=backups)) / path.stem
        path.rename(backup)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--codex-home", action="append", type=Path, default=[],
                        help="Additional Codex configuration directory (repeatable).")
    parser.add_argument("--prebuilt-apps", type=Path,
                        help="Install matching prebuilt apps from this directory.")
    parser.add_argument("--applications-dir", type=Path,
                        help="Install or reuse the menu bar app in this Applications directory.")
    args = parser.parse_args()
    home = Path.home()
    applications_dir = args.applications_dir
    if applications_dir is None and (Path("/Applications") / APP_NAME).exists():
        if not os.access("/Applications", os.W_OK):
            raise SystemExit("Use the package installer to update Agent CLI Pomodoro in /Applications.")
        applications_dir = Path("/Applications")
    agent, menubar_agent, menubar_updated = install(
        home, args.codex_home, args.prebuilt_apps, applications_dir)
    activate_agent(agent, home)
    activate_menubar(menubar_agent, menubar_updated)
    active_app = Path(plistlib.loads(menubar_agent.read_bytes())["ProgramArguments"][0]).parents[2]
    retire_legacy_apps(home, active_app)
    print("Pomodoro installed. Run 'pomodoro' to open the menu or 'pomodoro start' to begin a focus session.")


if __name__ == "__main__":
    main()
