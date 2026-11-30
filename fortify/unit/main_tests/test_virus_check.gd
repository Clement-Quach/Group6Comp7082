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


class CaptureQuarantine:
	extends virusQuarantineTool
	var locked_paths: Array[String] = []

	func lockFile(path: String) -> Error:
		locked_paths.append(path)
		return OK


var _host: Node
var _main: tool_main
var _gui: CaptureGui
var _scanner: virusCheckTool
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
	assert_eq(result, "file not found: " + missing + "\n")
	assert_eq(_gui.messages, ["file not found: " + missing + "\n"])


func test_check_virus_reports_clean_file_and_heuristic_results() -> void:
	_write_sample("ordinary project notes")
	_attach_in_memory_database()

	var result := _scanner.checkVirus(PackedStringArray([_sample_path]))

	assert_true(result.contains("virus false: " + _sample_path))
	assert_true(result.contains("No suspicious strings detected."))
	assert_true(result.contains("Classification: Low"))
	assert_true(_gui.messages.is_empty())


func test_check_virus_handles_empty_file() -> void:
	_write_sample("")
	_attach_in_memory_database()

	var result := _scanner.checkVirus(PackedStringArray([_sample_path]))

	assert_true(result.contains("virus false: " + _sample_path))
	assert_true(result.contains("No suspicious strings detected."))
	assert_true(result.contains("Classification: Empty"))


func test_check_virus_includes_heuristic_findings_for_signature_clean_file() -> void:
	var sample_bytes := "powershell -enc payload".to_utf8_buffer()
	for byte_value in 255:
		sample_bytes.append(byte_value + 1)
	_write_sample_bytes(sample_bytes)
	_attach_in_memory_database()

	var result := _scanner.checkVirus(PackedStringArray([_sample_path]))

	assert_true(result.contains("virus false: " + _sample_path))
	assert_true(result.contains("Command Execution | Medium | powershell -enc"))
	assert_true(result.contains("Classification: High"))
	assert_true(result.contains("Warning: File has high entropy."))


func test_check_virus_continues_after_missing_path_in_batch() -> void:
	_write_sample("ordinary project notes")
	_attach_in_memory_database()
	var missing := _sample_path + ".missing"

	var result := _scanner.checkVirus(PackedStringArray([missing, _sample_path]))

	assert_true(result.begins_with("file not found: " + missing + "\n"))
	assert_true(result.contains("virus false: " + _sample_path))
	assert_eq(_gui.messages, ["file not found: " + missing + "\n"])


func test_check_virus_quarantines_user_signature_match() -> void:
	_write_sample("known malware fixture")
	var database := _attach_in_memory_database()
	var hash := _scanner.hash_file(_sample_path)
	assert_eq(database._user.add_hash(hash, "Fixture malware", "unit-test", 123), OK)
	var quarantine := CaptureQuarantine.new()
	_main.add_child(quarantine)
	_scanner.quarantine = quarantine

	var result := _scanner.checkVirus(PackedStringArray([_sample_path]))

	assert_true(result.begins_with("virus found: %s (Fixture malware, your database)" % _sample_path))
	assert_true(result.contains("No suspicious strings detected."))
	assert_eq(quarantine.locked_paths, [_sample_path])


func _attach_in_memory_database() -> virusDB:
	var database := virusDB.new()
	database._official = SignatureStore.new(false)
	database._user = SignatureStore.new(false)
	database._whitelist = SignatureStore.new(false)
	_main.add_child(database)
	_scanner.database = database
	return database


func _write_sample(contents: String) -> void:
	var file := FileAccess.open(_sample_path, FileAccess.WRITE)
	file.store_string(contents)
	file.close()


func _write_sample_bytes(contents: PackedByteArray) -> void:
	var file := FileAccess.open(_sample_path, FileAccess.WRITE)
	file.store_buffer(contents)
	file.close()
