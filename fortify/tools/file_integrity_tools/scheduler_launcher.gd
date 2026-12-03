class_name SchedulerLauncher
extends RefCounted

## Starts the stand-alone Python monitor (scheduler/integrity_scheduler.py) from inside Godot, so the
## user does not have to open a terminal. Used by the Schedule dialog when the user presses Save.
##
## - If a monitor is already running it is left alone (it reloads the saved schedule by itself).
## - Otherwise a new one is started detached (it keeps running after Godot is closed).
##
## Windows only for now. NOTE (Ubuntu, future): use "python3" instead of pythonw/python, and start it with
## OS.create_process the same way; the script path logic below already works on any OS.
##
## Needs the project folder on disk (editor / debug run). In an exported build res:// is packed and the
## scheduler folder is not included, so start() reports an error instead of failing silently.

const SCRIPT_RES_PATH := "res://tools/file_integrity_tools/scheduler/integrity_scheduler.py"

## pythonw.exe has no console window; python.exe is the fallback (a console window will show).
const PYTHON_CANDIDATES := ["pythonw.exe", "pyw.exe", "python.exe", "py.exe"]

enum Status { ALREADY_RUNNING, STARTED, ERROR }

## Returns { "status": Status, "message": String }.
static func ensure_running() -> Dictionary:
	var script := ProjectSettings.globalize_path(SCRIPT_RES_PATH)
	if not FileAccess.file_exists(SCRIPT_RES_PATH) and not FileAccess.file_exists(script):
		return _result(Status.ERROR, "Scheduler script not found: %s (scheduler only runs from the project folder)" % script)

	var python := _find_python()
	if python.is_empty():
		return _result(Status.ERROR, "Python not found. Install Python 3.9+ and tick 'Add to PATH', then press Save again.")

	# Silent probe: exit code 0 = a monitor already holds the lock.
	var probe_code := OS.execute(python, [script, "--is-running"])
	if probe_code == 0:
		return _result(Status.ALREADY_RUNNING, "Scheduler is already running; it picks up the new schedule automatically.")

	var pid := OS.create_process(python, [script])
	if pid <= 0:
		return _result(Status.ERROR, "Could not start the scheduler with %s. Start it manually: python \"%s\"" % [python, script])
	return _result(Status.STARTED, "Scheduler started (pid %d)." % pid)

static func _find_python() -> String:
	for candidate in PYTHON_CANDIDATES:
		# --version exits 0 on a working interpreter; -1 means it could not be started at all.
		if OS.execute(candidate, ["--version"]) == 0:
			return candidate
	return ""

static func _result(status: Status, message: String) -> Dictionary:
	return {"status": status, "message": message}
