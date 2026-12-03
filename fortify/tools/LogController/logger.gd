extends Node

## Opens and manages the application's general, results, and virus log files.
## Set as a global inside of the godot editor.
## Log files are stored under `user://Logs` in date-named text files.
var file: FileAccess
var results: FileAccess
var virusResults: FileAccess

## Opens today's log files for general messages, results, and virus scan reports.
func _ready() -> void:
	file = create_log_file("Logs")
	results = create_log_file("Logs/Results")
	virusResults = create_log_file("Logs/VirusResults")
## Writes a message to the general log and flushes it to disk.
func InfoLog(message: String) -> void:
	file.store_line(message)
	file.flush()

## Writes an error message to the general log and flushes it to disk.
func ErrorLog(message: String) -> void:
	file.store_line(message)
	file.flush()

## Writes a message to the results log and flushes it to disk.
func resultLog(message: String) -> void:
	results.store_line(message)
	results.flush()

## Writes a timestamped message to the virus results log and flushes it to disk.
func virusLog(message:String) -> void:
	virusResults.store_line("[%s] %s" % [Time.get_time_string_from_system(), message])
	virusResults.flush()

## Creates or opens today's log file in the specified `user://` folder.
##
## Creates the folder if needed. Existing files are opened for reading and
## writing, with new entries appended at the end. New files receive a creation
## date line. Returns `null` and reports an error if the file cannot be opened.
func create_log_file(folder: String) -> FileAccess:
	var directory := "user://%s" % folder
	DirAccess.make_dir_recursive_absolute(
		ProjectSettings.globalize_path(directory)
	)

	var date := Time.get_date_dict_from_system()
	var filename := "%04d-%02d-%02d.txt" % [
		date.year, date.month, date.day
	]
	var path := "%s/%s" % [directory, filename]
	var existed := FileAccess.file_exists(path)
	var mode := FileAccess.READ_WRITE if existed else FileAccess.WRITE
	var log_file := FileAccess.open(path, mode)

	if log_file == null:
		push_error("Could not open log file: %s" % path)
		return null

	if existed:
		log_file.seek_end()
	else:
		log_file.store_line("Created on: " + filename)

	return log_file
