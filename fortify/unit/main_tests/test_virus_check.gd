extends GutTest

class CaptureGui:
	extends Node
	var messages: Array[String] = []
	func printToTerminal(message: String) -> void:
		messages.append(message)


class NoUiFileDialogManager:
	extends FileDialogManager
	func _ready() -> void:
		pass


var _host: Node
var _main: tool_main
var _gui: CaptureGui
var _scanner: virusCheckTool
var _database: virusDB
var _sample_path := ""


func before_each() -> void:
	_sample_path = "user://gut_virus_check_%d_%d.txt" % [OS.get_process_id(), Time.get_ticks_usec()]
	_host = Node.new()
	_gui = CaptureGui.new()
	_gui.name = "Control"
	_host.add_child(_gui)

	_main = tool_main.new()
	_host.add_child(_main)
	var dialog := NoUiFileDialogManager.new()
	dialog.name = "FileDialogManager"
	_main.add_child(dialog)
	_scanner = virusCheckTool.new()
	_main.add_child(_scanner)
	_main.virusCheck = _scanner
	add_child(_host)


func after_each() -> void:
	if FileAccess.file_exists(_sample_path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(_sample_path))
	if is_instance_valid(_database):
		_database.free()
	if is_instance_valid(_host):
		_host.free()


func test_hash_file_matches_sha256_and_empty_file_returns_sentinel() -> void:
	_write_sample("known text")
	var context := HashingContext.new()
	context.start(HashingContext.HASH_SHA256)
	context.update("known text".to_utf8_buffer())
	var expected := context.finish().hex_encode()
	assert_eq(_scanner.hash_file(_sample_path), expected)

	_write_sample("")
	assert_eq(_scanner.hash_file(_sample_path), "0")


func test_check_virus_reports_missing_file_without_database_access() -> void:
	var missing := _sample_path + ".missing"
	var result := _scanner.checkVirus(PackedStringArray([missing]))
	assert_true(result.contains("Virus scan complete"))
	assert_true(result.contains("Files selected: 1"))
	assert_true(result.contains("Not scanned: 1"))
	assert_true(result.contains("NOT SCANNED — file not found\nPath: " + missing))
	assert_true(_gui.messages.is_empty())


func test_check_virus_reports_clean_file_and_heuristic_results() -> void:
	_write_sample("ordinary text from a document")
	_use_in_memory_database()

	var result := _scanner.checkVirus(PackedStringArray([_sample_path]))

	assert_true(result.contains("Files selected: 1"))
	assert_true(result.contains("Files checked: 1"))
	assert_true(result.contains("Known threat signature matches: 0"))
	assert_true(result.contains("No heuristic warnings: 1"))
	assert_true(result.contains("NO KNOWN MATCH OR HEURISTIC FLAGS"))
	assert_true(result.contains("This is not a guarantee that the file is safe."))
	assert_true(_gui.messages.is_empty())


func test_check_virus_includes_heuristic_findings_for_signature_clean_file() -> void:
	var data := "powershell -enc payload\n".to_ascii_buffer()
	for byte_value in range(1, 256):
		data.append(byte_value)
	_write_sample_bytes(data)
	_use_in_memory_database()

	var result := _scanner.checkVirus(PackedStringArray([_sample_path]))

	assert_true(result.contains("Known threat signature matches: 0"))
	assert_true(result.contains("Review recommended: 1"))
	assert_true(result.contains("REVIEW RECOMMENDED — no known threat signature matched"))
	assert_true(result.contains("Command Execution | potential impact: Medium | indicator: powershell -enc"))
	assert_true(result.contains("File randomness: "))
	assert_true(result.contains("does not confirm malware"))
	assert_true(_gui.messages.is_empty())


func test_check_virus_continues_after_missing_path_in_batch() -> void:
	_write_sample("ordinary text from a document")
	_use_in_memory_database()
	var missing := _sample_path + ".missing"

	var result := _scanner.checkVirus(PackedStringArray([missing, _sample_path]))

	assert_true(result.contains("Files selected: 2"))
	assert_true(result.contains("Files checked: 1"))
	assert_true(result.contains("Not scanned: 1"))
	assert_true(result.contains("No heuristic warnings: 1"))
	assert_true(result.contains("NOT SCANNED — file not found\nPath: " + missing))
	assert_true(_gui.messages.is_empty())


func test_check_virus_handles_empty_file() -> void:
	_write_sample("")
	_use_in_memory_database()

	var result := _scanner.checkVirus(PackedStringArray([_sample_path]))

	assert_true(result.contains("No heuristic warnings: 1"))
	assert_true(result.contains("File contents: empty; byte randomness could not be measured."))
	assert_false(result.contains("Review recommended: 1"))


func test_check_virus_reports_existing_file_as_not_scanned_without_database() -> void:
	_write_sample("ordinary text")

	var result := _scanner.checkVirus(PackedStringArray([_sample_path]))

	assert_true(result.contains("Files checked: 0"))
	assert_true(result.contains("Not scanned: 1"))
	assert_true(result.contains("NOT SCANNED — virus database is unavailable"))


func test_check_virus_empty_selection_returns_without_scanning() -> void:
	var result := _scanner.checkVirus(PackedStringArray())
	assert_eq(result, "Virus scan not run.\nNo files were selected.\n")
	assert_true(_gui.messages.is_empty())


func _write_sample(contents: String) -> void:
	var file := FileAccess.open(_sample_path, FileAccess.WRITE)
	file.store_string(contents)
	file.close()


func _write_sample_bytes(data: PackedByteArray) -> void:
	var file := FileAccess.open(_sample_path, FileAccess.WRITE)
	file.store_buffer(data)
	file.close()


func _use_in_memory_database() -> void:
	_database = virusDB.new()
	_database._official = SignatureStore.new(false)
	_database._user = SignatureStore.new(false)
	_database._whitelist = SignatureStore.new(false)
	_scanner.database = _database
