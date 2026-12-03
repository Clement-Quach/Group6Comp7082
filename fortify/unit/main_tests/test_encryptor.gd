extends GutTest
## Tests file encryption, decryption, in-place round trips, and failure handling.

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
var _manager: Encryptor
var _gui: CaptureGui
var _plain_path := ""
var _encrypted_path := ""
var _restored_path := ""


func before_each() -> void:
	var base := "user://gut_encrypt_%d_%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	_plain_path = base + ".txt"
	_encrypted_path = base + ".encrypted"
	_restored_path = base + ".restored.txt"

	_host = Node.new()
	_gui = CaptureGui.new()
	_gui.name = "Control"
	_host.add_child(_gui)
	_main = tool_main.new()
	_host.add_child(_main)
	var dialog := NoUiFileDialogManager.new()
	dialog.name = "FileDialogManager"
	_main.add_child(dialog)
	_manager = Encryptor.new()
	_main.add_child(_manager)
	_main.encryptor = _manager
	add_child(_host)
	_main.terminal_printed.connect(_gui.printToTerminal)


func after_each() -> void:
	_remove_file(_plain_path)
	_remove_file(_encrypted_path)
	_remove_file(_restored_path)
	if is_instance_valid(_host):
		_host.free()


## Verifies encrypting and then decrypting to separate paths restores the original contents.
func test_encrypt_then_decrypt_restores_original_bytes() -> void:
	var original := "temporary encryption test data"
	var file := FileAccess.open(_plain_path, FileAccess.WRITE)
	file.store_string(original)
	file.close()

	assert_eq(_manager.encrypt_file(_plain_path, "test password", _encrypted_path), OK)
	assert_true(FileAccess.file_exists(_encrypted_path))
	assert_eq(_manager.decrypt_file(_encrypted_path, "test password", _restored_path), OK)
	assert_eq(FileAccess.get_file_as_string(_restored_path), original)


## Verifies in-place encryption changes the file and in-place decryption restores it, with terminal completion messages.
func test_encrypt_and_decrypt_in_place_restores_original_contents() -> void:
	var original := "in-place encryption fixture"
	var file := FileAccess.open(_plain_path, FileAccess.WRITE)
	file.store_string(original)
	file.close()

	assert_eq(_manager.encrypt_file(_plain_path, "same-path password"), OK)
	assert_ne(FileAccess.get_file_as_bytes(_plain_path), original.to_utf8_buffer())
	assert_eq(_manager.decrypt_file(_plain_path, "same-path password"), OK)
	assert_eq(FileAccess.get_file_as_string(_plain_path), original)
	assert_true(_gui.messages[-2].contains("Encryption complete"))
	assert_true(_gui.messages[-1].contains("Decryption complete"))


## Verifies decrypting a missing encrypted file reports failure and creates no output.
func test_missing_encrypted_input_does_not_create_decrypted_output() -> void:
	var file := FileAccess.open(_plain_path, FileAccess.WRITE)
	file.store_string("encrypted fixture")
	file.close()
	assert_eq(_manager.encrypt_file(_plain_path, "correct password", _encrypted_path), OK)

	var missing_encrypted_path := _encrypted_path + ".missing"
	var result := _manager.decrypt_file(missing_encrypted_path, "password", _restored_path)

	assert_ne(result, OK)
	assert_false(FileAccess.file_exists(_restored_path))
	assert_true(_gui.messages.back().contains("Decryption failed"))
	assert_true(_gui.messages.back().contains("selected encrypted file could not be found"))


## Verifies encrypting a missing source reports failure and creates no output.
func test_missing_input_reports_failure_and_does_not_create_output() -> void:
	var result := _manager.encrypt_file(_plain_path + ".missing", "password", _encrypted_path)

	assert_ne(result, OK)
	assert_false(FileAccess.file_exists(_encrypted_path))
	assert_true(_gui.messages.back().contains("Encryption failed"))
	assert_true(_gui.messages.back().contains("could not read the selected file"))


func _remove_file(path: String) -> void:
	if not path.is_empty() and FileAccess.file_exists(path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
