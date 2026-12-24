import argparse
import importlib.util
import plistlib
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
PACKAGE_ID = "io.github.diegonzn.agent-cli-pomodoro.installer"
ARCHITECTURES = ("arm64", "x86_64")
SOURCE_FILES = (
    "COPYRIGHT",
    "LICENSE",
    "PomodoroMenuBar.swift",
    "PomodoroNotifier.swift",
    "ActivityPanelController.swift",
    "ActivityReport.swift",
    "ActivityDashboard.swift",
    "ActivityCharts.swift",
    "TimerPanelControls.swift",
    "README.md",
    "activity.py",
    "activity-template.html",
    "context-footer.py",
    "install-pomodoro.py",
    "pomodoro.py",
    "statusline-command.sh",
    "tomato-focus.icns",
    "tomato-focus.png",
    "tomato-menubar.png",
)


def load_installer():
    path = ROOT / "install-pomodoro.py"
    spec = importlib.util.spec_from_file_location("pomodoro_installer", path)
    if spec is None or spec.loader is None:
        raise SystemExit(f"Cannot load installer source at {path}")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def copy_sources(destination):
    destination.mkdir(parents=True)
    for name in SOURCE_FILES:
        shutil.copy2(ROOT / name, destination / name)


def build_app(installer, destination, source_name, icon_name, bundle_id,
              display_name, executable_name, extra_resources=(), allow_known_exec=False,
              extra_sources=()):
    app, _ = installer.build_app_bundle(
        destination,
        ROOT / source_name,
        ROOT / icon_name,
        bundle_id,
        display_name,
        executable_name,
        allow_known_exec=allow_known_exec,
        extra_resources=tuple(ROOT / name for name in extra_resources),
        architectures=ARCHITECTURES,
        extra_sources=tuple(ROOT / name for name in extra_sources),
    )
    binary = app / "Contents/MacOS" / executable_name
    architectures = set(subprocess.check_output(
        ["/usr/bin/lipo", "-archs", str(binary)], text=True).split())
    if architectures != set(ARCHITECTURES):
        raise SystemExit(f"{binary} has unexpected architectures: {sorted(architectures)}")
    return app


def build_package(output, version):
    installer = load_installer()
    output.parent.mkdir(parents=True, exist_ok=True)
    disk_image = output.with_suffix(".dmg")
    with tempfile.TemporaryDirectory(prefix="agent-cli-pomodoro-pkg-", dir=output.parent) as temporary:
        package_root = Path(temporary) / "root"
        support = package_root / "Library/Application Support/Agent CLI Pomodoro"
        source_directory = support / "Source"
        apps_directory = support / "Apps"
        apps_directory.mkdir(parents=True)
        copy_sources(source_directory)
        build_app(
            installer,
            apps_directory / "PomodoroBar.app",
            "PomodoroMenuBar.swift",
            "tomato-focus.icns",
            installer.MENUBAR_ID,
            "Agent CLI Pomodoro",
            "PomodoroMenuBar",
            extra_resources=("tomato-menubar.png",),
            extra_sources=installer.MENUBAR_EXTRA_SOURCES,
        )
        component_plist = Path(temporary) / "components.plist"
        component_plist.write_bytes(plistlib.dumps([{
            "RootRelativeBundlePath": str((apps_directory / installer.APP_NAME).relative_to(package_root)),
            "BundleIsRelocatable": False,
            "BundleIsVersionChecked": False,
            "BundleOverwriteAction": "upgrade",
        }]))
        temporary_package = Path(temporary) / output.name
        subprocess.run([
            "/usr/bin/pkgbuild",
            "--root", str(package_root),
            "--component-plist", str(component_plist),
            "--scripts", str(ROOT / "packaging/scripts"),
            "--identifier", PACKAGE_ID,
            "--version", version,
            "--install-location", "/",
            str(temporary_package),
        ], check=True)
        temporary_package.replace(output)
        app_name = "PomodoroBar.app"
        background = Path(temporary) / "installer-background.tiff"
        subprocess.run([
            "/usr/bin/swift", str(ROOT / "packaging/dmg-background.swift"), str(background),
        ], check=True)

        dmg_apps_directory = Path(temporary) / "dmg-apps"
        dmg_apps_directory.mkdir()
        dmg_app = dmg_apps_directory / app_name
        shutil.copytree(apps_directory / app_name, dmg_app, copy_function=shutil.copy2)
        resources = dmg_app / "Contents/Resources"
        shutil.copy2(output, resources / "Pomodoro-Setup.pkg")
        subprocess.run([
            "/usr/bin/codesign", "--force", "--sign", "-", str(dmg_app),
        ], check=True)
        subprocess.run([
            "/usr/bin/codesign", "--verify", "--deep", "--strict", str(dmg_app),
        ], check=True)

        settings = Path(temporary) / "dmgbuild-settings.py"
        settings.write_text(
            f"files = [{str(dmg_app)!r}]\n"
            "symlinks = {'Applications': '/Applications'}\n"
            f"background = {str(background)!r}\n"
            "filesystem = 'APFS'\n"
            "format = 'UDZO'\n"
            "default_view = 'icon-view'\n"
            "arrange_by = None\n"
            "icon_size = 164\n"
            "text_size = 16\n"
            "label_pos = 'bottom'\n"
            "icon_locations = {'PomodoroBar.app': (225, 229), 'Applications': (525, 229)}\n"
            "window_rect = ((100, 100), (760, 527))\n"
            "show_status_bar = False\n"
            "show_tab_view = False\n"
            "show_toolbar = False\n"
            "show_pathbar = False\n"
            "show_sidebar = False\n",
            encoding="utf-8",
        )
        dmgbuild_command = Path(sys.executable).with_name("dmgbuild")
        if not dmgbuild_command.is_file():
            located = shutil.which("dmgbuild")
            if located is None:
                raise SystemExit(
                    "Install packaging requirements with: "
                    "python3 -m pip install -r packaging/requirements.txt"
                )
            dmgbuild_command = Path(located)
        temporary_disk_image = Path(temporary) / disk_image.name
        subprocess.run([
            str(dmgbuild_command), "-s", str(settings),
            "Agent CLI Pomodoro", str(temporary_disk_image),
        ], check=True)
        temporary_disk_image.replace(disk_image)
    print(f"Built drag-and-drop disk image: {disk_image}")


def main():
    parser = argparse.ArgumentParser(description="Build the universal macOS installer package.")
    parser.add_argument("--version", default="1.0.0", help="Package version (default: 1.0.0).")
    parser.add_argument("--output", type=Path, help="Output package path.")
    args = parser.parse_args()
    if re.fullmatch(r"[0-9]+(?:\.[0-9]+){1,2}", args.version) is None:
        raise SystemExit("Version must contain two or three numeric components.")
    output = args.output or ROOT / "dist" / f"Agent-CLI-Pomodoro-{args.version}-universal.pkg"
    build_package(output.expanduser().resolve(), args.version)
    print(f"Built universal installer: {output.expanduser().resolve()}")


if __name__ == "__main__":
    main()
