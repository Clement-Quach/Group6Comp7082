"""Locates Godot's `user://` folder from outside Godot, so the scheduler can read the
files the Godot app writes there (the schedule config, the local hash DB).

Godot's rules (app name comes from `config/name` in project.godot):
    Windows : %APPDATA%\\Godot\\app_userdata\\<name>
    macOS   : ~/Library/Application Support/Godot/app_userdata/<name>
    Linux   : $XDG_DATA_HOME (default ~/.local/share)/godot/app_userdata/<name>
With `application/config/use_custom_user_dir=true` the folder is <data root>/<custom name> instead.

NOTE (Ubuntu, future): the macOS/Linux branches follow Godot's documented layout but have not been
tested on those systems yet. Only Windows is verified.

Override for unusual setups: set the FORTIFY_USER_DIR environment variable.
"""
from __future__ import annotations

import os
import re
import sys
from pathlib import Path

CONFIG_NAME = "integrity_schedule.json"   # the bridge file: written by the Godot dialog, read by the monitor

_SECTION_RE = re.compile(r"^\[(.+)\]\s*$")
_KV_RE = re.compile(r"^([\w/]+)\s*=\s*(.*?)\s*$")


def read_app_settings(project_dir: Path) -> tuple[str, str | None]:
    """Returns (app name, custom user dir name or None) from <project_dir>/project.godot."""
    name = ""
    use_custom = False
    custom_name = ""
    section = ""
    try:
        text = (Path(project_dir) / "project.godot").read_text(encoding="utf-8")
    except OSError:
        text = ""
    for line in text.splitlines():
        line = line.strip()
        m = _SECTION_RE.match(line)
        if m:
            section = m.group(1)
            continue
        if section != "application":
            continue
        kv = _KV_RE.match(line)
        if not kv:
            continue
        key, value = kv.group(1), kv.group(2).strip('"')
        if key == "config/name":
            name = value
        elif key == "config/use_custom_user_dir":
            use_custom = value.lower() == "true"
        elif key == "config/custom_user_dir_name":
            custom_name = value
    if not name:
        name = Path(project_dir).name        # Godot's own fallback is the project name; folder name is the best guess
    return name, (custom_name if use_custom and custom_name else None)


def godot_user_dir(project_dir: Path, env: dict | None = None, platform: str | None = None) -> Path:
    """Absolute path of the project's `user://` folder (it may not exist yet)."""
    env = os.environ if env is None else env
    if env.get("FORTIFY_USER_DIR"):
        return Path(env["FORTIFY_USER_DIR"])

    platform = platform or sys.platform
    name, custom = read_app_settings(project_dir)

    if platform.startswith("win"):
        data_root = Path(env.get("APPDATA") or Path.home() / "AppData" / "Roaming")
        godot_root = data_root / "Godot"
    elif platform == "darwin":
        data_root = Path.home() / "Library" / "Application Support"
        godot_root = data_root / "Godot"
    else:  # Linux and other Unix
        data_root = Path(env.get("XDG_DATA_HOME") or Path.home() / ".local" / "share")
        godot_root = data_root / "godot"

    return data_root / custom if custom else godot_root / "app_userdata" / name


def default_config_path(project_dir: Path, **kw) -> Path:
    return godot_user_dir(project_dir, **kw) / CONFIG_NAME
