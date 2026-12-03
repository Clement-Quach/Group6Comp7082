# Copy this file into your Godot project as res://unit/main_tests/test_tool_main.gd to run it.
# It tests tool_main's routing and decision logic with fake dependencies.
# The fakes prevent UI dialogs, network requests, and real file operations.

extends GutTest
## Tests tool_main command routing and UI feedback with fake dependencies.

const SAMPLE_FILE := "res://tests/sample.txt"
const SAMPLE_DIR := "res://tests"
const SAMPLE_BACKUP := "res://tests/sample.txt.bak_2026-01-01"
const SAMPLE_ENCRYPTED := "res://tests/sample.txt.fencrypt"


class FakeFileDialogManager:
	extends FileDialogManager
	var next_result: Dictionary = {"cancelled": true}
	var requests: Array = []
	var last_mode: int = -1
	var last_filters: Array = []

	func _ready() -> void:
		pass

	func openDialog(mode: FileDialog.FileMode, filterArray: Array[String] = []) -> Dictionary:
		last_mode = mode
		last_filters = filterArray.duplicate()
		requests.append({"mode": mode, "filters": last_filters.duplicate()})
		return next_result.duplicate(true)


class FakeAIManager:
	extends AIManager
	var ask_count := 0
	var report_count := 0
	var last_prompt := ""
	var last_report_input := ""
	var ask_response := "AI answer"
	var report_response := "Report body"

	func ask(prompt: String, _system_prompt: String = "") -> String:
		ask_count += 1
		last_prompt = prompt
		await get_tree().process_frame
		return ask_response

	func generateReport(log_text: String) -> String:
		report_count += 1
		last_report_input = log_text
		await get_tree().process_frame
		return report_response


class FakeBackupManager:
	extends fileBackupManager
	var calls: Array = []

	func create_backup(path: String) -> Error:
		calls.append({"method": "create_backup", "path": path})
		return OK

	func restore_by_backup(path: String) -> Error:
		calls.append({"method": "restore_by_backup", "path": path})
		return OK

	func restore_from_backup(path: String) -> Error:
		calls.append({"method": "restore_from_backup", "path": path})
		return OK


class FakeEncryptor:
	extends Encryptor
	var calls: Array = []

	func encrypt_file(path: String, password: String, output_path: String = "") -> Error:
		calls.append({"method": "encrypt", "path": path, "password": password, "output": output_path})
		return OK

	func decrypt_file(path: String, password: String, output_path: String = "") -> Error:
		calls.append({"method": "decrypt", "path": path, "password": password, "output": output_path})
		return OK


class FakeNetworkScanner:
	extends NetworkScanner
	var arp_result := "ARP results"
	var ports_result := "Port results"
	var arp_calls := 0
	var ports_calls := 0

	func get_arp_table() -> String:
		arp_calls += 1
		return arp_result

	func get_open_ports() -> String:
		ports_calls += 1
		return ports_result


class FakeVirusCheck:
	extends virusCheckTool
	var checked_file_sets: Array = []
	var checked_directories: Array[String] = []

	func checkVirus(paths: PackedStringArray) -> String:
		checked_file_sets.append(paths.duplicate())
		return "virus scan result"

	func checkDirectory(path: String) -> String:
		checked_directories.append(path)
		return "directory scan result"


class FakeVirusDatabase:
	extends virusDB
	var update_result: Dictionary = {"error": OK, "message": "Definitions ready"}
	var last_host: Node
	var last_force := true
	var added_user_hashes: Array = []
	var added_whitelist_hashes: Array = []
	var next_add_error: Error = OK

	func update_official(host: Node, force: bool = false) -> Dictionary:
		last_host = host
		last_force = force
		await get_tree().process_frame
		return update_result

	func add_user_hash(hex: String, sig_name: String = "UserAdded") -> Error:
		added_user_hashes.append({"hex": hex, "name": sig_name})
		return next_add_error

	func add_whitelist_hash(hex: String, sig_name: String = "Whitelisted") -> Error:
		added_whitelist_hashes.append({"hex": hex, "name": sig_name})
		return next_add_error


class FakeQuarantine:
	extends VirusQuarantineTool
	var locked_files: Array = []

	func lock_file(path: String, reason: String = "") -> Error:
		locked_files.append({"path": path, "reason": reason})
		return OK

class FakeMetricsTool:
	extends PerformanceMetrics
	var accept_calls := 0
	var unavailable_flag := false

	func is_unavailable() -> bool:
		return unavailable_flag

	func accept_current_as_normal() -> void:
		accept_calls += 1
		status = {"state": "ok"}
		updated.emit("status", OK)

var _host: Node
var _main: tool_main
var _terminal: UITerminal
var _dialog: FakeFileDialogManager
var _ai: FakeAIManager
var _backup: FakeBackupManager
var _encryptor: FakeEncryptor
var _network: FakeNetworkScanner
var _virus_check: FakeVirusCheck
var _database: FakeVirusDatabase
var _quarantine: FakeQuarantine
var _metrics: FakeMetricsTool


func before_each() -> void:
	_host = Node.new()

	_main = tool_main.new()
	_main.name = "tool_main"
	_host.add_child(_main)

	_terminal = UITerminal.new()
	_terminal.name = "UITerminal"
	_host.add_child(_terminal)

	_dialog = FakeFileDialogManager.new()
	_dialog.name = "FileDialogManager"
	_main.add_child(_dialog)

	_ai = FakeAIManager.new()
	_backup = FakeBackupManager.new()
	_encryptor = FakeEncryptor.new()
	_network = FakeNetworkScanner.new()
	_virus_check = FakeVirusCheck.new()
	_database = FakeVirusDatabase.new()
	_quarantine = FakeQuarantine.new()
	_metrics = FakeMetricsTool.new()
	for dependency in [_ai, _backup, _encryptor, _network, _virus_check, _database, _quarantine]:
		_main.add_child(dependency)

	_main.aiManager = _ai
	_main.fileBackup = _backup
	_main.encryptor = _encryptor
	_main.networkScanner = _network
	_main.virusCheck = _virus_check
	_main.virusDatabase = _database
	_main.virusQuarantine = _quarantine
	_main.metricsTool = _metrics

	# Put Nodes in the scene tree so @onready bindings and UITerminal._ready() run.
	add_child(_host)

	# Connect the local _main instance's terminal_printed signal to _terminal so
	# tests remain isolated from any global ToolMain autoload.
	if _main.has_signal("terminal_printed") and not _main.terminal_printed.is_connected(_terminal._on_terminal_printed):
		_main.terminal_printed.connect(_terminal._on_terminal_printed)


func after_each() -> void:
	if is_instance_valid(_main) and is_instance_valid(_terminal):
		if _main.has_signal("terminal_printed") and _main.terminal_printed.is_connected(_terminal._on_terminal_printed):
			_main.terminal_printed.disconnect(_terminal._on_terminal_printed)
	if is_instance_valid(_host):
		_host.free()


func _select_file(path: String) -> void:
	_dialog.next_result = {"cancelled": false, "path": path}


## Verifies terminal output from tool_main reaches the connected UI terminal.
func test_print_to_terminal_emits_signal_to_ui_terminal() -> void:
	_main.printToTerminal("hello")
	assert_eq(_terminal.text, "hello")


## Verifies the file scan command requests multiple files, forwards them to the virus checker, and displays its result.
func test_check_for_virus_uses_selected_files_and_prints_results() -> void:
	var paths := PackedStringArray([SAMPLE_FILE, "res://tests/another.txt"])
	_dialog.next_result = {"cancelled": false, "paths": paths}

	await _main.checkForVirus()

	assert_eq(_dialog.last_mode, FileDialog.FILE_MODE_OPEN_FILES)
	assert_eq(_dialog.last_filters, [""])
	assert_eq(_virus_check.checked_file_sets, [paths])
	assert_true(_terminal.text.ends_with("virus scan result"))


## Verifies the directory scan command requests a folder, forwards it to the checker, and displays its result.
func test_check_directory_scans_selected_directory_and_prints_results() -> void:
	_select_file(SAMPLE_DIR)

	await _main.checkDirForVirus()

	assert_eq(_dialog.last_mode, FileDialog.FILE_MODE_OPEN_DIR)
	assert_true(_dialog.last_filters.is_empty())
	assert_eq(_virus_check.checked_directories, [SAMPLE_DIR])
	assert_true(_terminal.text.ends_with("directory scan result"))


## Verifies selected files are hashed and added to the user-signature or allow-list database.
func test_add_file_as_virus_and_exception_forward_hash_to_database() -> void:
	_database.next_add_error = OK
	_select_file(SAMPLE_FILE)
	var expected_hash := _main.hash_file(SAMPLE_FILE)

	var virus_err: Error = await _main.addFileAsVirus()
	assert_eq(virus_err, OK)
	assert_eq(_dialog.last_mode, FileDialog.FILE_MODE_OPEN_FILE)
	assert_eq(_dialog.last_filters, [""])
	assert_eq(_database.added_user_hashes.size(), 1)
	assert_eq(_database.added_user_hashes[0]["hex"], expected_hash)

	_select_file(SAMPLE_FILE)
	var exc_err: Error = await _main.addFileAsException()
	assert_eq(exc_err, OK)
	assert_eq(_database.added_whitelist_hashes.size(), 1)
	assert_eq(_database.added_whitelist_hashes[0]["hex"], expected_hash)


## Verifies definition updates call the database and display success or failure messages.
func test_update_definitions_calls_database_and_reports_success_or_error() -> void:
	_database.update_result = {"error": OK, "message": "Definitions ready"}
	await _main.updateDefinitions()
	assert_eq(_database.last_host, _main)
	assert_false(_database.last_force)
	assert_true(_terminal.text.ends_with("Definitions ready\n"))

	_database.update_result = {"error": ERR_CANT_CONNECT, "message": "offline"}
	await _main.updateDefinitions()
	assert_true(_terminal.text.ends_with("database update failed: offline\n"))


## Verifies the selected file path is passed to the quarantine tool.
func test_lock_file_forwards_selected_path_to_quarantine() -> void:
	_select_file(SAMPLE_FILE)
	await _main.lockFile()
	assert_eq(_quarantine.locked_files.size(), 1)
	assert_eq(_quarantine.locked_files[0]["path"], SAMPLE_FILE)


## Verifies blank questions are rejected and valid questions are sent to the AI with its answer displayed.
func test_ask_ai_ignores_blank_prompt_and_displays_answer() -> void:
	await _main.askAI("   \n  ")
	assert_eq(_ai.ask_count, 0)
	assert_true(_terminal.text.ends_with("type a question first\n"))

	await _main.askAI("Is this safe?")
	assert_eq(_ai.ask_count, 1)
	assert_eq(_ai.last_prompt, "Is this safe?")
	assert_true(_terminal.text.ends_with("AI: AI answer\n\n"))


## Verifies the report generator receives both network and port scan results.
func test_generate_report_uses_scan_results_and_prints_report() -> void:
	await _main.generateReport()

	var expected := "Network Scan:\nARP results\n\nPort Scan:\nPort results"
	var actual := _ai.last_report_input

	var no_whitespace := RegEx.new()
	no_whitespace.compile("\\s+")

	expected = no_whitespace.sub(expected, "", true)
	actual = no_whitespace.sub(actual, "", true)

	assert_eq(actual, expected)


## Verifies backup and restore commands forward valid paths and reject unsupported .bak files.
func test_backup_commands_forward_paths_and_reject_plain_bak_file() -> void:
	_select_file(SAMPLE_FILE)
	await _main.compressFile()
	assert_eq(_backup.calls.back(), {"method": "create_backup", "path": SAMPLE_FILE})

	_select_file("res://tests/old.bak")
	await _main.decompressFile()
	assert_true(_terminal.text.ends_with("Cannot select .bak files for this operation.\n"))

	_select_file(SAMPLE_BACKUP)
	await _main.decompressFile()
	assert_eq(_backup.calls.back(), {"method": "restore_by_backup", "path": SAMPLE_BACKUP})

	_select_file(SAMPLE_BACKUP)
	await _main.unpackFile()
	assert_eq(_dialog.last_filters, ["*.bak_*"])
	assert_eq(_backup.calls.back(), {"method": "restore_from_backup", "path": SAMPLE_BACKUP})


## Verifies individual network commands and the combined scan use scanner results.
func test_network_commands_and_full_scan_use_scanner_results() -> void:
	_main.networkScan()
	assert_true(_terminal.text.ends_with("ARP results"))

	_main.portScan()
	assert_true(_terminal.text.ends_with("Port results"))

	var result := _main.runFullScan()
	assert_eq(result, {"network": "ARP results", "ports": "Port results"})
	assert_eq(_network.arp_calls, 2)
	assert_eq(_network.ports_calls, 2)


## Verifies encryption commands pass the chosen paths, passwords, and output names to the encryptor.
func test_encryption_commands_forward_paths_passwords_and_output_names() -> void:
	_select_file(SAMPLE_FILE)
	await _main.encrypt("secret")
	assert_eq(_encryptor.calls.back(), {
		"method": "encrypt", "path": SAMPLE_FILE, "password": "secret", "output": SAMPLE_FILE + ".fencrypt"
	})

	_select_file(SAMPLE_ENCRYPTED)
	await _main.decrypt("secret")
	assert_eq(_encryptor.calls.back(), {
		"method": "decrypt", "path": SAMPLE_ENCRYPTED, "password": "secret", "output": SAMPLE_ENCRYPTED + ".dat"
	})

	_select_file(SAMPLE_FILE)
	await _main.encrypt_in_place("secret")
	assert_eq(_encryptor.calls.back(), {
		"method": "encrypt", "path": SAMPLE_FILE, "password": "secret", "output": ""
	})

	_select_file(SAMPLE_ENCRYPTED)
	await _main.decrypt_in_place("secret")
	assert_eq(_encryptor.calls.back(), {
		"method": "decrypt", "path": SAMPLE_ENCRYPTED, "password": "secret", "output": ""
	})

## Verifies metrics wrapper methods forward samples, status, availability, acceptance, and update signals.
func test_metrics_wrappers_forward_status_samples_and_signals() -> void:
	var received: Array = []
	var cb := func(channel: String, err: Error) -> void:
		received.append({"channel": channel, "err": err})

	_main.connectMetricsUpdated(cb)
	_metrics.short_samples = [{"cpu": 12.0, "ram": 40.0}]
	_metrics.long_samples = [{"cpu": 12.0, "ram": 40.0}]
	_metrics.status = {"state": "suspicious"}
	_metrics.unavailable_flag = false

	assert_eq(_main.getShortMetricSamples().size(), 1)
	assert_eq(_main.getLongMetricSamples().size(), 1)
	assert_eq(_main.getMetricStatus().get("state"), "suspicious")
	assert_false(_main.isMetricsUnavailable())

	_main.acceptMetricsAsNormal()
	assert_eq(_metrics.accept_calls, 1)
	assert_eq(_main.getMetricStatus().get("state"), "ok")
	assert_eq(received.size(), 1)
	assert_eq(received[0]["channel"], "status")
	assert_eq(received[0]["err"], OK)

	_metrics.unavailable_flag = true
	assert_true(_main.isMetricsUnavailable())

	_main.disconnectMetricsUpdated(cb)
	_metrics.updated.emit("short", OK)
	assert_eq(received.size(), 1)

## Verifies cancelling file dialogs prevents downstream scan, database, quarantine, backup, and encryption actions.
func test_cancelled_dialogs_skip_work() -> void:
	_dialog.next_result = {"cancelled": true}

	await _main.checkForVirus()
	await _main.checkDirForVirus()
	var virus_err: Error = await _main.addFileAsVirus()
	var exc_err: Error = await _main.addFileAsException()
	await _main.lockFile()
	await _main.compressFile()
	await _main.decompressFile()
	await _main.unpackFile()
	await _main.encrypt("secret")
	await _main.decrypt("secret")
	await _main.encrypt_in_place("secret")
	await _main.decrypt_in_place("secret")

	assert_eq(virus_err, ERR_SKIP)
	assert_eq(exc_err, ERR_SKIP)
	assert_true(_virus_check.checked_file_sets.is_empty())
	assert_true(_virus_check.checked_directories.is_empty())
	assert_true(_database.added_user_hashes.is_empty())
	assert_true(_database.added_whitelist_hashes.is_empty())
	assert_true(_quarantine.locked_files.is_empty())
	assert_true(_backup.calls.is_empty())
	assert_true(_encryptor.calls.is_empty())
	assert_true(_terminal.text.ends_with("file backup cancelled"))
