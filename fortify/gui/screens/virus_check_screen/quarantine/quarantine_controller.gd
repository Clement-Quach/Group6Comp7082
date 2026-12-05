@tool
class_name QuarantineController
extends Node
## Manages the Quarantine UIPanel header, batch controls, and DataTable actions.
##
## Attaches a close button and batch/table controls to a `UIPanel`, populates
## quarantined file records from `/root/ToolMain`, handles unlock, whitelist,
## and delete actions, and prompts for destination overwrite conflicts.

signal close_requested

@export var panel: UIPanel
@export var icon_unlock: Texture2D
@export var icon_whitelist: Texture2D
@export var icon_delete: Texture2D

const COLOR_GREEN := Color(0.30, 0.78, 0.45)
const COLOR_BLUE := Color(0.35, 0.65, 0.95)
const COLOR_RED := Color(0.92, 0.32, 0.32)

var _close_button: Button
var _batch_row: HBoxContainer
var _btn_add_file: Button
var _btn_unlock_all: Button
var _btn_whitelist_all: Button
var _btn_delete_all: Button
var _table: DataTable
var _pending_overwrite_mode: String = "unlock"


func _ready() -> void:
	if panel == null:
		panel = UIPanel.find_panel(self)
	if panel == null:
		push_warning("QuarantineController: No UIPanel found.")
		return

	if not panel.is_node_ready():
		await panel.ready

	_init_panel_ui()


func _init_panel_ui() -> void:
	panel.title = "Quarantine"
	panel.show_header = true

	_setup_header()
	_setup_body()

	if not Engine.is_editor_hint():
		var main := get_node_or_null("/root/ToolMain")
		if main != null and main.has_method("connectQuarantineChanged"):
			main.connectQuarantineChanged(reload_table)
		else:
			push_warning("QuarantineController: /root/ToolMain missing or lacks connectQuarantineChanged.")

	reload_table()


## Refreshes table rows and batch button states from `/root/ToolMain` or clears them.
##
## Clears rows and disables batch actions in editor mode or when `/root/ToolMain`
## is missing; otherwise loads quarantine records into `_table` and updates
## batch buttons for the loaded record IDs.
func reload_table() -> void:
	if _table == null:
		return

	if Engine.is_editor_hint():
		_table.set_table_data(_quarantine_columns(), [], _quarantine_actions(), false)
		_update_batch_buttons([])
		return

	var main := get_node_or_null("/root/ToolMain")
	if main == null:
		_table.set_table_data(_quarantine_columns(), [], _quarantine_actions(), false)
		_update_batch_buttons([])
		return

	var rows: Array[Dictionary] = []
	var keys: Array = []

	for id in main.getQuarantineIds():
		var rec: Dictionary = main.getQuarantineRecord(id)
		if rec.is_empty():
			continue
		var ts := int(rec.get("quarantined_at", 0))
		var orig := str(rec.get("original_path", ""))
		rows.append({
			"key": id,
			"cells": [_format_timestamp(ts), orig],
			"tooltips": ["", orig],
		})
		keys.append(id)

	_table.set_table_data(_quarantine_columns(), rows, _quarantine_actions(), false)
	_update_batch_buttons(keys)


func _setup_header() -> void:
	if panel.header_right == null or _close_button != null:
		return

	_close_button = Button.new()
	_close_button.name = "CloseButton"
	_close_button.text = "✕"
	_close_button.tooltip_text = "Close"

	var empty_style := StyleBoxEmpty.new()
	_close_button.add_theme_stylebox_override(&"hover", empty_style)
	_close_button.add_theme_stylebox_override(&"pressed", empty_style)
	_close_button.add_theme_stylebox_override(&"hover_pressed", empty_style)
	_close_button.add_theme_stylebox_override(&"focus", empty_style)
	_close_button.add_theme_color_override(&"font_hover_color", Color.WHITE)
	_close_button.add_theme_color_override(&"font_pressed_color", Color.WHITE)
	_close_button.add_theme_color_override(&"font_focus_color", Color.WHITE)

	_close_button.pressed.connect(func() -> void:
		close_requested.emit()
	)
	panel.header_right.add_child(_close_button)


func _setup_body() -> void:
	if panel.body == null:
		return

	if _batch_row == null:
		_batch_row = HBoxContainer.new()
		_batch_row.name = "BatchActionsRow"
		_batch_row.add_theme_constant_override("separation", 8)
		panel.body.add_child(_batch_row)

		_btn_add_file = _make_colored_batch_button(
			"Add File",
			COLOR_GREEN,
			func() -> void:
				if Engine.is_editor_hint():
					return
				var main := get_node_or_null("/root/ToolMain")
				if main != null and main.has_method("lockFile"):
					main.lockFile()
		)
		_btn_add_file.name = "AddFileButton"

		var spacer := Control.new()
		spacer.name = "BatchSpacer"
		spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_batch_row.add_child(spacer)

		_btn_unlock_all = _make_colored_batch_button(
			"Unlock All",
			COLOR_GREEN,
			func() -> void:
				_table.trigger_action_by_id("unlock", _table.get_all_keys())
		)
		_btn_whitelist_all = _make_colored_batch_button(
			"Unlock & Whitelist All",
			COLOR_BLUE,
			func() -> void:
				_table.trigger_action_by_id("whitelist", _table.get_all_keys())
		)
		_btn_delete_all = _make_colored_batch_button(
			"Delete All",
			COLOR_RED,
			func() -> void:
				_table.trigger_action_by_id("delete", _table.get_all_keys())
		)

	if _table == null:
		_table = DataTable.new()
		_table.name = "DataTable"
		_table.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_table.size_flags_vertical = Control.SIZE_EXPAND_FILL
		_table.set_batch_bar_visible(false)
		_table.action_requested.connect(_on_table_action_requested)
		_table.overwrite_requested.connect(_on_table_overwrite_requested)
		panel.body.add_child(_table)


func _quarantine_columns() -> Array[Dictionary]:
	return [
		{"id": "timestamp", "label": "Timestamp", "expand": false, "min_width": 165},
		{"id": "original_path", "label": "Original Path", "expand": true, "min_width": 120, "clip_front": true},
	]


func _quarantine_actions() -> Array[Dictionary]:
	return [
		{
			"id": "unlock",
			"label": "Unlock",
			"batch_label": "Unlock All",
			"color": COLOR_GREEN,
			"icon": icon_unlock,
			"tooltip": "Unlock and restore",
			"warning": "Unlock and restore %d quarantined item(s)?",
		},
		{
			"id": "whitelist",
			"label": "Unlock & Whitelist",
			"batch_label": "Unlock & Whitelist All",
			"color": COLOR_BLUE,
			"icon": icon_whitelist,
			"tooltip": "Unlock, restore, and add to whitelist",
			"warning": "Unlock and whitelist %d quarantined item(s)?\n(will bypass virus scans in the future)",

		},
		{
			"id": "delete",
			"label": "Delete",
			"batch_label": "Delete All",
			"color": COLOR_RED,
			"icon": icon_delete,
			"tooltip": "Delete permanently",
			"warning": "Warning: Permanently delete %d quarantined item(s)?\n(This cannot be undone)",
		},
	]


func _on_table_action_requested(action_id: String, keys: Array) -> void:
	if Engine.is_editor_hint() or keys.is_empty():
		return

	var main := get_node_or_null("/root/ToolMain")
	if main == null:
		return

	var typed_ids: Array[String] = []
	for k in keys:
		typed_ids.append(str(k))

	match action_id:
		"unlock":
			_run_unlock(main, typed_ids, false)
		"whitelist":
			_run_whitelist(main, typed_ids, false)
		"delete":
			main.deleteQuarantineFiles(typed_ids)
			reload_table()


func _on_table_overwrite_requested(keys: Array) -> void:
	if Engine.is_editor_hint() or keys.is_empty():
		return

	var main := get_node_or_null("/root/ToolMain")
	if main == null:
		return

	var typed_ids: Array[String] = []
	for k in keys:
		typed_ids.append(str(k))

	if _pending_overwrite_mode == "whitelist":
		_run_whitelist(main, typed_ids, true)
	else:
		_run_unlock(main, typed_ids, true)


func _run_unlock(main: Node, ids: Array[String], force_overwrite: bool) -> void:
	var conflicts: Array[String] = []
	for id in ids:
		var single_id: Array[String] = [id]
		var err: Error = main.unlockQuarantineFiles(single_id, force_overwrite)
		if err == ERR_ALREADY_EXISTS:
			conflicts.append(id)

	reload_table()

	if not conflicts.is_empty():
		_pending_overwrite_mode = "unlock"
		_table.prompt_overwrite(
			conflicts,
			"%d item(s) could not be restored because a file already exists at the destination.\nForce overwrite or back off?"
			% conflicts.size()
		)


func _run_whitelist(main: Node, ids: Array[String], force_overwrite: bool) -> void:
	var conflicts: Array[String] = []
	for id in ids:
		var rec: Dictionary = main.getQuarantineRecord(id)
		var dest_path := str(rec.get("original_path", ""))
		var single_id: Array[String] = [id]
		var err: Error = main.whitelistQuarantineFiles(single_id, force_overwrite)
		if err == ERR_ALREADY_EXISTS and not dest_path.is_empty() and FileAccess.file_exists(dest_path) and not force_overwrite:
			conflicts.append(id)

	reload_table()

	if not conflicts.is_empty():
		_pending_overwrite_mode = "whitelist"
		_table.prompt_overwrite(
			conflicts,
			"%d item(s) could not be restored and whitelisted because a file already exists at the destination.\nForce overwrite or back off?"
			% conflicts.size()
		)


func _update_batch_buttons(keys: Array) -> void:
	var has_items := not keys.is_empty()
	if _btn_unlock_all != null:
		_btn_unlock_all.disabled = not has_items
	if _btn_whitelist_all != null:
		_btn_whitelist_all.disabled = not has_items
	if _btn_delete_all != null:
		_btn_delete_all.disabled = not has_items


func _make_colored_batch_button(text: String, accent: Color, on_press: Callable) -> Button:
	var btn := Button.new()
	btn.text = text
	btn.pressed.connect(on_press)

	var normal_style := StyleBoxFlat.new()
	normal_style.bg_color = accent.darkened(0.35)
	normal_style.border_color = accent
	normal_style.set_border_width_all(1)
	normal_style.set_corner_radius_all(4)
	normal_style.set_content_margin_all(6)

	var hover_style := normal_style.duplicate()
	hover_style.bg_color = accent.darkened(0.18)

	var pressed_style := normal_style.duplicate()
	pressed_style.bg_color = accent.darkened(0.5)

	var disabled_style := normal_style.duplicate()
	disabled_style.bg_color = accent.darkened(0.65)
	disabled_style.border_color = accent.darkened(0.45)

	btn.add_theme_stylebox_override(&"normal", normal_style)
	btn.add_theme_stylebox_override(&"hover", hover_style)
	btn.add_theme_stylebox_override(&"pressed", pressed_style)
	btn.add_theme_stylebox_override(&"disabled", disabled_style)
	btn.add_theme_color_override(&"font_color", Color.WHITE)
	btn.add_theme_color_override(&"font_hover_color", Color.WHITE)
	btn.add_theme_color_override(&"font_pressed_color", Color.WHITE)
	btn.add_theme_color_override(&"font_disabled_color", Color(0.85, 0.85, 0.85, 0.5))

	_batch_row.add_child(btn)
	return btn


func _format_timestamp(unix_sec: int) -> String:
	if unix_sec <= 0:
		return "Unknown"
	var dt := Time.get_datetime_dict_from_unix_time(unix_sec)
	return "%04d-%02d-%02d %02d:%02d" % [
		dt.get("year", 0),
		dt.get("month", 0),
		dt.get("day", 0),
		dt.get("hour", 0),
		dt.get("minute", 0),
	]
