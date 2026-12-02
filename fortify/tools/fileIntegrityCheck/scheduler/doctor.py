"""`python integrity_scheduler.py --doctor`: prints what the scheduler would use and what is wrong.

Read-only: it never runs a check, never writes the config, and never starts the monitor.
Exit code: 0 = no [FAIL], 1 = at least one [FAIL]  ([WARN] does not fail).
"""
from __future__ import annotations

import json
import os
import shutil
import subprocess
import sys
from datetime import datetime
from pathlib import Path
from typing import Callable

import godot_locator
import schedule_logic as sl
import user_dir

TASK_NAME = "FortifyIntegrityScheduler"   # keep in sync with install_task.ps1
PROJECT_DB = Path("tools") / "fileIntegrityCheck" / "trusted_hashes.json"
LOCAL_DB_NAME = "local_hashes.json"


class Report:
    def __init__(self) -> None:
        self.fails = 0
        self.warns = 0

    def _line(self, tag: str, label: str, detail: str) -> None:
        print(f"  [{tag:<4}] {label:<22} {detail}")

    def ok(self, label: str, detail: str = "") -> None:
        self._line("OK", label, detail)

    def info(self, label: str, detail: str = "") -> None:
        self._line("INFO", label, detail)

    def warn(self, label: str, detail: str = "") -> None:
        self.warns += 1
        self._line("WARN", label, detail)

    def fail(self, label: str, detail: str = "") -> None:
        self.fails += 1
        self._line("FAIL", label, detail)

    @staticmethod
    def section(title: str) -> None:
        print(f"\n{title}")


def _count_records(path: Path) -> int | None:
    """Number of records in a hash DB file; None if it is not valid JSON."""
    try:
        data = json.loads(path.read_text(encoding="utf-8") or "{}")
    except (OSError, json.JSONDecodeError):
        return None
    return len(data) if isinstance(data, dict) else None


def _task_registered() -> bool | None:
    """Windows Task Scheduler entry present? None if it cannot be determined (not Windows)."""
    if os.name != "nt":
        return None   # Ubuntu (future): check a systemd user unit / crontab here
    try:
        r = subprocess.run(["schtasks", "/Query", "/TN", TASK_NAME], capture_output=True, text=True, timeout=15,
                           creationflags=getattr(subprocess, "CREATE_NO_WINDOW", 0))
    except (OSError, subprocess.TimeoutExpired):
        return None
    return r.returncode == 0


def run_doctor(project: Path, config: Path, state: Path,
               monitor_running: Callable[[], bool], now: datetime | None = None) -> int:
    now = now or datetime.now()
    rep = Report()
    print("Fortify integrity scheduler - doctor")

    # ── Python ──
    rep.section("Python")
    rep.ok("interpreter", f"{sys.executable} ({sys.version.split()[0]})")
    if os.name == "nt":
        pyw = shutil.which("pythonw.exe")
        (rep.ok if pyw else rep.warn)("pythonw.exe", pyw or "not on PATH (install_task.ps1 needs it for the logon task)")

    # ── Project / user:// ──
    rep.section("Project")
    if (project / "project.godot").is_file():
        rep.ok("project folder", str(project))
    else:
        rep.fail("project folder", f"no project.godot in {project} (use --project)")
    udir = config.parent
    (rep.ok if udir.is_dir() else rep.warn)("user:// folder", f"{udir}" + ("" if udir.is_dir() else "  (not created yet: open the dashboard once)"))

    # ── Config ──
    rep.section("Schedule config")
    schedule: sl.Schedule | None = None
    if not config.is_file():
        rep.fail("config file", f"{config} does not exist - open the dashboard, Schedule dialog, and press Save")
    else:
        try:
            schedule = sl.load_schedule(config)
        except sl.ConfigError as e:
            rep.fail("config file", f"{config} is invalid: {e}")
        else:
            rep.ok("config file", str(config))
            months = "All" if len(schedule.months) == 12 else ",".join(sl.MONTHS[m - 1] for m in sorted(schedule.months))
            days = "All" if len(schedule.weekdays) == 7 else ",".join(sl.DAYS[d] for d in sorted(schedule.weekdays))
            rep.info("schedule", f"enabled={schedule.enabled} months={months} days={days} time={schedule.at:%H:%M}")
            if not schedule.enabled:
                rep.warn("enabled", "integrity check is switched off in the dialog - nothing will run")
            else:
                nxt = sl.next_due(schedule, now)
                rep.info("next scheduled run", nxt.isoformat(sep=" ", timespec="minutes") if nxt else "none within a year")

    # ── Godot ──
    rep.section("Godot")
    configured = schedule.godot_executable_path if schedule else ""
    exe, rejected = godot_locator.resolve_godot(configured)
    if configured:
        rep.info("configured path", configured)
    else:
        rep.info("configured path", "(empty - auto-detect)")
    if exe is None:
        rep.fail("godot", "no working Godot found. Tried:")
        for p, why in rejected:
            print(f"           - {p}: {why}")
        print("           Fix: set the path in the Schedule dialog, or set the GODOT_PATH environment variable.")
    else:
        used_configured = bool(configured) and os.path.normcase(str(exe)) == os.path.normcase(str(Path(configured)))
        if used_configured:
            rep.ok("godot", str(exe))
        else:
            rep.warn("godot", f"{exe}  (configured path unusable; auto-detected instead)")
            for p, why in rejected:
                print(f"           skipped {p}: {why}")
        if "console" not in exe.name.lower() and os.name == "nt":
            rep.warn("console build", "not a *_console.exe build: works, but output/exit code may be limited")

    # ── Databases ──
    rep.section("Hash databases")
    proj_db = project / PROJECT_DB
    n = _count_records(proj_db) if proj_db.is_file() else None
    if proj_db.is_file():
        (rep.ok if n is not None else rep.warn)("project DB (debug)", f"{proj_db}: " + (f"{n} records" if n is not None else "not valid JSON, ignored"))
    else:
        rep.info("project DB (debug)", "absent (optional, debug only)")
    local_db = udir / LOCAL_DB_NAME
    if local_db.is_file():
        n = _count_records(local_db)
        (rep.ok if n is not None else rep.fail)("local DB", f"{local_db}: " + (f"{n} records" if n is not None else "not valid JSON"))
    else:
        rep.info("local DB", f"{local_db} absent: nothing registered yet (a check then reports 0 records, exit 0)")

    # ── Monitor state ──
    rep.section("Monitor")
    if monitor_running():
        rep.ok("monitor process", "running")
    else:
        rep.warn("monitor process", "not running - start it: python integrity_scheduler.py   (or install_task.ps1 -StartNow)")
    reg = _task_registered()
    if reg is True:
        rep.ok("logon task", f"{TASK_NAME} is registered")
    elif reg is False:
        rep.info("logon task", f"{TASK_NAME} not registered (optional: install_task.ps1)")
    last = sl.load_last_run(state)
    rep.info("last run", last.isoformat(sep=" ", timespec="seconds") if last else "none recorded yet")

    # ── Logs ──
    rep.section("Logs")
    log_dir = project / "Logs" / "integrity"
    rep.info("monitor log", str(log_dir / "scheduler.log"))
    if schedule and schedule.log_file_path:
        rep.info("integrity log", schedule.log_file_path)
    else:
        rep.info("integrity log", f"{log_dir} (daily integrity_YYYY-MM-DD.log)")

    print(f"\nResult: {rep.fails} problem(s), {rep.warns} warning(s)")
    return 1 if rep.fails else 0
