extends Node

## Manages a filesystem file dialog and reports the user's selection or cancellation.
##
## Call [method openDialog] to show the dialog. When it finishes, the result is
## emitted through [signal dialog_finished].
class_name FileDialogManager

var fileDialog: FileDialog

## Emitted when the user selects a file, selects a directory, or cancels.
##
## The result dictionary contains a `cancelled` field and either a `path` or
## `paths` field, depending on the selection mode.
signal dialog_finished(result: Dictionary)

## Creates the FileDialog, adds it as a child, and connects its completion signals.
func _ready() -> void:
	fileDialog = FileDialog.new()
	add_child(fileDialog)

	fileDialog.access = FileDialog.ACCESS_FILESYSTEM

	# Connect signals 
	fileDialog.file_selected.connect(_on_file_selected)
	fileDialog.files_selected.connect(_on_files_selected)
	fileDialog.dir_selected.connect(_on_dir_selected)
	fileDialog.canceled.connect(_on_dialog_cancelled)


## Opens the dialog with the requested selection mode and optional file filters.
##
## Each filter should use the format accepted by [method FileDialog.add_filter].
## The function waits until the user selects something or cancels, then returns
## the result dictionary emitted through [signal dialog_finished].
func openDialog(
	mode: FileDialog.FileMode,
	filterArray: Array[String] = []
) -> Dictionary:

	fileDialog.file_mode = mode
	fileDialog.filters.clear()

	for filter in filterArray:
		if filter != "":
			fileDialog.add_filter(filter)

	fileDialog.popup_centered(Vector2i(800, 600))

	# Wait for either selection or cancellation
	var result: Dictionary = await dialog_finished

	return result


## Handles selection of a single file and reports its path.
func _on_file_selected(path: String) -> void:
	dialog_finished.emit({
		"cancelled": false,
		"path": path
	})


## Handles selection of multiple files and reports their paths.
func _on_files_selected(paths: PackedStringArray) -> void:
	dialog_finished.emit({
		"cancelled": false,
		"paths": paths
	})


## Handles directory selection and reports the selected directory path.
func _on_dir_selected(path: String) -> void:
	dialog_finished.emit({
		"cancelled": false,
		"path": path
	})


## Reports that the user cancelled the dialog.
func _on_dialog_cancelled() -> void:
	dialog_finished.emit({
		"cancelled": true
	})
	print("dialog cancel")
