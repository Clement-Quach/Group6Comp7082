extends Node

##A tool to create a compressed version of a file, serving as a backup.
## uses a ZSTD compression algroithm based on the FileAccess functions
## backups ares stored as .bak files.
class_name fileBackupManager
@onready var toolMain:tool_main = $".."


##takes a file and stores it as a .bak file inside the same directory [br]
##[param path] the target files path that you want to make a backup of.
func create_backup(path: String) -> Error:
	if not FileAccess.file_exists(path):
		_report_failure("Backup", path, ERR_FILE_NOT_FOUND, "The selected file could not be found.")
		return ERR_FILE_NOT_FOUND

	var source := FileAccess.open(path, FileAccess.READ)
	if source == null:
		var source_open_error := FileAccess.get_open_error()
		_report_failure("Backup", path, source_open_error, "Fortify could not read the selected file. Check the file permissions.")
		return source_open_error
	var original_size := source.get_length()
	var data := source.get_buffer(original_size)
	var read_error := source.get_error()
	source.close()
	if read_error != OK or data.size() != original_size:
		var err := read_error if read_error != OK else ERR_FILE_CORRUPT
		_report_failure("Backup", path, err, "Fortify could not read the complete file, so no backup was created.")
		return err
	var datetime := Time.get_datetime_string_from_system(false, true)

	# Replace colons with hyphens for filesystem compatibility
	datetime = datetime.replace(":", "-")
	var backup_path := path + ".bak_" + datetime
	var backup := FileAccess.open(
		backup_path,
		FileAccess.WRITE
	)

	if backup == null:
		var backup_open_error := FileAccess.get_open_error()
		_report_failure("Backup", path, backup_open_error, "Fortify could not create the backup file. Check the folder permissions and available disk space.")
		return backup_open_error


	var compressed := data.compress(FileAccess.COMPRESSION_ZSTD)
	backup.store_32(data.size())
	backup.store_buffer(compressed)
	var write_error := backup.get_error()
	backup.close()
	if write_error != OK:
		_report_failure("Backup", path, write_error, "Fortify could not finish writing the backup.")
		return write_error

	toolMain.printToTerminal("Backup created\nOriginal file: %s\nBackup copy: %s\n" % [path, backup_path])
	
	return OK
	
##takes a normal file, finds its backup, and then overwrites the original. Restores to the last backup made of that file [br]
##[param path] a file that has had a backup made of it before. 
func restore_by_backup(path: String) -> Error:
	var directory := path.get_base_dir()
	var filename := path.get_file()

	var dir := DirAccess.open(directory)
	if dir == null:
		_report_failure("Restore", path, ERR_CANT_OPEN, "Fortify could not open the file's folder. Check that the folder exists and you have permission to access it.")
		return ERR_CANT_OPEN

	dir.list_dir_begin()

	var newest_backup := ""
	var entry := dir.get_next()

	while entry != "":
		if entry.begins_with(filename + ".bak_"):
			if entry > newest_backup:
				newest_backup = entry

		entry = dir.get_next()

	dir.list_dir_end()

	if newest_backup == "":
		_report_failure("Restore", path, ERR_FILE_NOT_FOUND, "No backup was found for this file.")
		return ERR_FILE_NOT_FOUND

	return restore_from_backup(directory.path_join(newest_backup))
	
## Takes a .bak file and restores the original file beside it. [br]
##[param path] a .bak_ file made by fortify
func restore_from_backup(backup_path: String) -> Error:
	if backup_path.find(".bak_") == -1:
		_report_failure("Restore", backup_path, ERR_INVALID_PARAMETER, "Choose a Fortify backup file with a .bak_ timestamp in its name.")
		return ERR_INVALID_PARAMETER
	if not FileAccess.file_exists(backup_path):
		_report_failure("Restore", backup_path, ERR_FILE_NOT_FOUND, "The selected backup file could not be found.")
		return ERR_FILE_NOT_FOUND

	var file := FileAccess.open(backup_path, FileAccess.READ)
	if file == null:
		var backup_open_error := FileAccess.get_open_error()
		_report_failure("Restore", backup_path, backup_open_error, "Fortify could not read the backup. Check the file permissions.")
		return backup_open_error

	if file.get_length() < 4:
		file.close()
		_report_failure("Restore", backup_path, ERR_FILE_CORRUPT, "The backup is incomplete or damaged.")
		return ERR_FILE_CORRUPT

	var original_size := file.get_32()
	var compressed := file.get_buffer(file.get_length() - 4)
	file.close()

	var data: PackedByteArray
	if original_size == 0:
		# decompress() rejects a zero output buffer. Give ZSTD one byte of
		# capacity; a valid empty payload still returns a zero-length array.
		data = PackedByteArray() if compressed.is_empty() else compressed.decompress(
			1,
			FileAccess.COMPRESSION_ZSTD
		)
	else:
		data = compressed.decompress(
			original_size,
			FileAccess.COMPRESSION_ZSTD
		)

	if data.size() != original_size:
		_report_failure("Restore", backup_path, ERR_FILE_CORRUPT, "The backup is incomplete or damaged, so Fortify could not restore it.")
		return ERR_FILE_CORRUPT

	var marker := ".bak_"
	var index := backup_path.find(marker)

	if index == -1:
		_report_failure("Restore", backup_path, ERR_INVALID_PARAMETER, "Fortify could not determine the original file name from this backup.")
		return ERR_INVALID_PARAMETER

	var original_path := backup_path.substr(0, index)
	var output := FileAccess.open(original_path, FileAccess.WRITE)
	if output == null:
		var output_open_error := FileAccess.get_open_error()
		_report_failure("Restore", original_path, output_open_error, "Fortify could not write the restored file. Check the folder permissions and available disk space.")
		return output_open_error

	output.store_buffer(data)
	var write_error := output.get_error()
	output.close()
	if write_error != OK:
		_report_failure("Restore", original_path, write_error, "Fortify could not finish writing the restored file.")
		return write_error

	toolMain.printToTerminal("Restore complete\nRestored from backup: %s\nSaved as: %s\nThe destination file was replaced if it already existed.\n" % [backup_path, original_path])
	return OK

##private function to write error messages to the terminal.[br]
##[param action] what was attempted, [br]
##[param path] what file was targeted,[br]
##[param err] what error occured,[br]
##[param reason] why did it happen,
func _report_failure(action: String, path: String, err: Error, reason: String) -> void:
	toolMain.printToTerminal("%s failed\nFile or folder: %s\nReason: %s\nTechnical detail: %s (code %d)\n" % [
		action, path, reason, error_string(err), err
	])
