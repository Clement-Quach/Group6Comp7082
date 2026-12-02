"""Finds the Godot project's user:// folder from outside Godot (the scheduler is plain Python).

Windows: %APPDATA%\\Godot\\app_userdata\\<config/name>
macOS:   ~/Library/Application Support/Godot/app_userdata/<config/name>
Linux:   ~/.local/share/godot/app_userdata/<config/name>   (untested on a real machine)

Overrides: env var FORTIFY_USER_DIR, or use_custom_user_dir / custom_user_dir_name in project.godot.
"""
from __future__ import annotations

import os
import re
import sys
from pathlib import Path

LOG_SUBDIR = Path("Logs") / "integrity"
CONFIG_NAME = "integrity_schedule.json"


def read_app_settings(project: Path) -> dict[str, str]:
    """Reads the [application] section of project.godot as plain strings (quotes removed)."""
    settings: dict[str, str] = {}
    try:
        text = (project / "project.godot").read_text(encoding="utf-8")
    except OSError:
        return settings
    in_app = False
    for line in text.splitlines():
        line = line.strip()
        if line.startswith("["):
            in_app = line == "[application]"
        elif in_app and "=" in line:
            key, _, value = line.partition("=")
            settings[key.strip()] = value.strip().strip('"')
    return settings


def godot_user_dir(project: Path, env=None, platform: str | None = None) -> Path:
    env = os.environ if env is None else env
    platform = platform or sys.platform
    if env.get("FORTIFY_USER_DIR"):
        return Path(env["FORTIFY_USER_DIR"])

    app = read_app_settings(project)
    name = app.get("config/name") or project.name
    if app.get("use_custom_user_dir") == "true":
        name = app.get("custom_user_dir_name") or name

    home = Path(env.get("USERPROFILE") or env.get("HOME") or Path.home())
    if platform.startswith("win"):
        base = Path(env.get("APPDATA") or home / "AppData" / "Roaming") / "Godot"
    elif platform == "darwin":
        base = home / "Library" / "Application Support" / "Godot"
    else:  # Linux / other (not tested on a real machine yet)
        base = Path(env.get("XDG_DATA_HOME") or home / ".local" / "share") / "godot"
    return base / "app_userdata" / name


def default_log_dir(project: Path) -> Path:
    """user://Logs/integrity - where both the Godot integrity log and the scheduler log are written."""
    return godot_user_dir(project) / LOG_SUBDIR


def default_config_path(project: Path) -> Path:
    """user://integrity_schedule.json - written by the Godot Schedule dialog."""
    return godot_user_dir(project) / CONFIG_NAME
