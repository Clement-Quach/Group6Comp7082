extends Node

##The Encryptor tool is used to lock and unlock a file by using sysmetrical encryption.
##Functions by using Godot's FileAccess functions. The class has functions to encrypt/decrypt in place or to a destination
class_name Encryptor
@onready var toolMain:tool_main = $".."


##function to encrypt a file based on a password using the Godot FileAcess classes encryption functions
##The function has 3 parameters [br]
## [param path] which takes in the path of the file you want to encrypt, [br]
## [param password] the password to base the encryption off of, [br]
## [param output_path] with a default value of "". file name destination to be written to. If left blank, overwrites the source file, [br]
##returns Error on fail or OK on success.
func encrypt_file(path: String, password: String, output_path: String = "") -> Error:
	var input := FileAccess.open(path, FileAccess.READ)
	if input == null:
		var source_open_error := FileAccess.get_open_error()
		_report_failure("Encryption", path, source_open_error, "Fortify could not read the selected file. Check that it exists and that you have permission to open it.")
		return source_open_error
	var data := input.get_buffer(input.get_length())
	input.close()

	var destination := output_path if not output_path.is_empty() else path
	var output := FileAccess.open_encrypted_with_pass(destination, FileAccess.WRITE, password)
	if output == null:
		var destination_open_error := FileAccess.get_open_error()
		_report_failure("Encryption", destination, destination_open_error, "Fortify could not create the encrypted file. Check the folder permissions and available disk space.")
		return destination_open_error
	output.store_buffer(data)
	var write_error := output.get_error()
	output.close()
	if write_error != OK:
		_report_failure("Encryption", destination, write_error, "Fortify could not finish writing the encrypted file.")
		return write_error

	if destination == path:
		toolMain.printToTerminal("Encryption complete\nThe selected file now contains encrypted data: %s\n" % destination)
	else:
		toolMain.printToTerminal("Encrypted copy created\nOriginal file: %s\nEncrypted copy: %s\n" % [path, destination])
	return OK

##function to Decrypt a file based on a password using the Godot FileAcess classes encryption functions
##The function has 3 parameters
## [param path] which takes in the path of the file you want to decrypt [br]
## [param password] the password to unlock the file, [br]
## [param output_path] with a default value of "". file name destination to be written to. If left blank, overwrites the source file,[br]
##returns Error on fail or OK on success.
func decrypt_file(path: String, password: String, output_path: String = "") -> Error:
	var input := FileAccess.open_encrypted_with_pass(path, FileAccess.READ, password)
	if input == null:
		var source_open_error := FileAccess.get_open_error()
		var reason := "Check the password and confirm the selected file is a Fortify encrypted file that is not damaged."
		if not FileAccess.file_exists(path):
			reason = "The selected encrypted file could not be found."
		_report_failure("Decryption", path, source_open_error, reason)
		return source_open_error
	var data := input.get_buffer(input.get_length())
	input.close()

	var destination := output_path if not output_path.is_empty() else path
	var output := FileAccess.open(destination, FileAccess.WRITE)
	if output == null:
		var destination_open_error := FileAccess.get_open_error()
		_report_failure("Decryption", destination, destination_open_error, "Fortify could not write the unlocked file. Check the folder permissions and available disk space.")
		return destination_open_error
	output.store_buffer(data)
	var write_error := output.get_error()
	output.close()
	if write_error != OK:
		_report_failure("Decryption", destination, write_error, "Fortify could not finish writing the unlocked file.")
		return write_error

	if destination == path:
		toolMain.printToTerminal("Decryption complete\nThe selected file was replaced with the unlocked contents: %s\n" % destination)
	else:
		toolMain.printToTerminal("Unlocked copy created\nEncrypted source: %s\nUnlocked copy: %s\n" % [path, destination])
	return OK

##private function to write error messages to the terminal.[br]
##[param action] what was attempted, [br]
##[param path] what file was targeted,[br]
##[param err] what error occured,[br]
##[param reason] why did it happen,
func _report_failure(action: String, path: String, err: Error, reason: String) -> void:
	toolMain.printToTerminal("%s failed\nFile: %s\nReason: %s\nTechnical detail: %s (code %d)\n" % [
		action, path, reason, error_string(err), err
	])
