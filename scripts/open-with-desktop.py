#!/usr/bin/env python3
import configparser
import os
import pathlib
import shutil
import subprocess
import sys
import urllib.parse

if len(sys.argv) < 2:
    sys.exit(1)

file = pathlib.Path(sys.argv[1]).resolve()
mime = subprocess.check_output(
    ["xdg-mime", "query", "filetype", str(file)],
    text=True
).strip()

launchers = [
    ("fuzzel", ["fuzzel", "--dmenu", "--prompt", "Open with: "]),
    ("wofi", ["wofi", "--dmenu", "--prompt", "Open with:"]),
    ("rofi", ["rofi", "-dmenu", "-p", "Open with"]),
]

launcher = next(
    ((name, cmd) for name, cmd in launchers if shutil.which(name)),
    None
)

if not launcher:
    print("Install fuzzel, wofi or rofi.")
    sys.exit(1)

apps = []

dirs = [
    pathlib.Path("/usr/share/applications"),
    pathlib.Path.home() / ".local/share/applications",
]

for directory in dirs:
    if not directory.exists():
        continue

    for desktop in directory.rglob("*.desktop"):
        config = configparser.ConfigParser(
            interpolation=None, strict=False
        )
        config.optionxform = str

        try:
            config.read(desktop, encoding="utf-8")
            entry = config["Desktop Entry"]
        except (OSError, KeyError, configparser.Error):
            continue

        if entry.get("Type") != "Application":
            continue
        if entry.get("Hidden", "false").lower() == "true":
            continue
        if entry.get("NoDisplay", "false").lower() == "true":
            continue

        try_exec = entry.get("TryExec")
        if try_exec and not shutil.which(try_exec):
            continue

        supported = entry.get("MimeType", "").split(";")
        if mime not in supported and "*/*" not in supported:
            continue

        name = entry.get("Name", desktop.stem)
        desktop_id = desktop.relative_to(directory).as_posix().replace("/", "-")

        apps.append((name, desktop_id, desktop))

# Убираем дубликаты по desktop ID
unique = {}
for app in apps:
    unique[app[1]] = app

apps = sorted(unique.values(), key=lambda x: x[0].lower())

if not apps:
    print(f"No applications registered for {mime}")
    sys.exit(1)

labels = [f"{name} [{desktop_id}]" for name, desktop_id, _ in apps]

name, command = launcher
result = subprocess.run(
    command,
    input="\n".join(labels),
    text=True,
    capture_output=True
)

selected = result.stdout.strip()
if not selected:
    sys.exit(0)

for app_name, desktop_id, desktop in apps:
    if selected == f"{app_name} [{desktop_id}]":
        uri = file.as_uri()
        subprocess.Popen(["gio", "launch", str(desktop), uri])
        break
