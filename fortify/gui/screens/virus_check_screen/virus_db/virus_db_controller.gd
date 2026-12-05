@tool
class_name VirusDbController
extends Node
## Manages the Hash Database UIPanel controls, mode selector, and DataTable actions.
##
## Attaches a whitelist/blacklist selector, close button, batch buttons, and
## a `DataTable` to a `UIPanel`, syncs entries from `/root/ToolMain`, supports
## async file hash addition with error notices, and removes selected or all
## hash entries.

signal close_requested

@export var panel: UIPanel
@export var icon_remove: Texture2D

const COLOR_GREEN := Color(0.30, 0.78, 0.45)
const COLOR_RED := Color(0.92, 0.32, 0.32)

enum DbMode { WHITELIST, BLACKLIST }

var _close_button: Button
var _mode_option: OptionButton
var _batch_row: HBoxContainer
var _btn_add_file: Button
var _btn_clear_all: Button
var _table: DataTable
var _db_mode: int = DbMode.WHITELIST


func _ready() -> void:
	if panel == null:
		panel = UIPanel.find_panel(self)
	if panel == null:
		push_warning("VirusDbController: No UIPanel found.")
		return

	if not panel.is_node_ready():
		await panel.ready

	_init_panel_ui()


func _init_panel_ui() -> void:
	panel.title = "Hash Database"
	panel.show_header = true

	_setup_header()
	_setup_body()

	if not Engine.is_editor_hint():
		var main := get_node_or_null("/root/ToolMain")
		if main != null and main.has_method("connectVirusDbChanged"):
			main.connectVirusDbChanged(reload_table)

	reload_table()


## Reloads rows and clear-all button state for the active whitelist/blacklist mode.
##
## Clears `_table` and disables `_btn_clear_all` in editor mode or when
## `/root/ToolMain` is unavailable; otherwise queries whitelist or personal DB
## entries from `/root/ToolMain`, formats timestamps, and updates the table.
func reload_table() -> void:
	if _table == null:
		return

	if Engine.is_editor_hint():
		_table.set_table_data(_db_columns(), [], _db_actions(), false)
		_update_batch_state(0)
		return

	var main := get_node_or_null("/root/ToolMain")
	if main == null:
		_table.set_table_data(_db_columns(), [], _db_actions(), false)
		_update_batch_state(0)
		return

	var entries: Array[Dictionary] = []
	if _db_mode == DbMode.WHITELIST:
		if main.has_method("getWhitelistEntries"):
			entries = main.getWhitelistEntries()
	else:
		if main.has_method("getPersonalDbEntries"):
			entries = main.getPersonalDbEntries()

	var rows: Array[Dictionary] = []
	for e in entries:
		var h := str(e.get("hash", ""))
		var sig_name := str(e.get("name", ""))
		var added_ts := int(e.get("added", 0))

		rows.append({
			"key": h,
			"cells": [_format_timestamp(added_ts), h, sig_name],
			"tooltips": ["", h, sig_name],
		})

	_table.set_table_data(_db_columns(), rows, _db_actions(), false)
	_update_batch_state(rows.size())


func _setup_header() -> void:
	if _mode_option == null:
		_mode_option = OptionButton.new()
		_mode_option.name = "DbModeSelector"
		_mode_option.add_item("Whitelist", DbMode.WHITELIST)
		_mode_option.add_item("Blacklist", DbMode.BLACKLIST)
		_mode_option.item_selected.connect(func(idx: int) -> void:
			_db_mode = _mode_option.get_item_id(idx)
			reload_table()
		)
		panel.add_next_to_title(_mode_option)

	if _close_button == null:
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
		panel.add_to_right(_close_button)


func _setup_body() -> void:
	if _batch_row == null:
		_batch_row = HBoxContainer.new()
		_batch_row.name = "DbActionsRow"
		_batch_row.add_theme_constant_override("separation", 8)

		_btn_add_file = _make_colored_button(
			"Add File",
			COLOR_GREEN,
			func() -> void:
				_add_file_to_current_db()
		)
		_btn_add_file.name = "AddFileButton"

		var spacer := Control.new()
		spacer.name = "BatchSpacer"
		spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_batch_row.add_child(spacer)

		_btn_clear_all = _make_colored_button(
			"Clear All",
			COLOR_RED,
			func() -> void:
				_table.trigger_action_by_id("remove", _table.get_all_keys())
		)
		_btn_clear_all.name = "ClearAllButton"

		panel.add_content(_batch_row, false)

	if _table == null:
		_table = DataTable.new()
		_table.name = "DataTable"
		_table.set_batch_bar_visible(false)
		_table.action_requested.connect(_on_table_action_requested)
		panel.add_content(_table, true)


func _db_columns() -> Array[Dictionary]:
	return [
		{"id": "added", "label": "Added", "expand": false, "min_width": 135},
		{"id": "hash", "label": "Hash", "expand": true, "min_width": 160, "clip_front": true},
		{"id": "name", "label": "Name", "expand": false, "min_width": 300},
	]


func _db_actions() -> Array[Dictionary]:
	return [
		{
			"id": "remove",
			"label": "Remove",
			"batch_label": "Clear All",
			"color": COLOR_RED,
			"icon": icon_remove,
			"tooltip": "Remove hash entry",
			"warning": "Remove %d hash(es) from the active database?\n(This cannot be undone)",
		},
	]


func _add_file_to_current_db() -> void:
	if Engine.is_editor_hint():
		return
	var main := get_node_or_null("/root/ToolMain")
	if main == null:
		return

	var err: Error = ERR_UNCONFIGURED
	if _db_mode == DbMode.WHITELIST:
		if main.has_method("addFileAsException"):
			err = await main.addFileAsException()
	else:
		if main.has_method("addFileAsVirus"):
			err = await main.addFileAsVirus()

	if err != OK and err != ERR_SKIP and _table != null:
		_table.show_notice("Add Failed", "Could not add file hash: %s" % error_string(err))


func _on_table_action_requested(action_id: String, keys: Array) -> void:
	if Engine.is_editor_hint() or keys.is_empty() or action_id != "remove":
		return

	var main := get_node_or_null("/root/ToolMain")
	if main == null:
		return

	for raw_key in keys:
		var h := str(raw_key)
		if h.is_empty():
			continue
		if _db_mode == DbMode.WHITELIST and main.has_method("removeWhitelistHash"):
			main.removeWhitelistHash(h)
		elif _db_mode == DbMode.BLACKLIST and main.has_method("removePersonalDbHash"):
			main.removePersonalDbHash(h)

	reload_table()


func _update_batch_state(row_count: int) -> void:
	if _btn_clear_all != null:
		_btn_clear_all.disabled = row_count <= 0


func _make_colored_button(text: String, accent: Color, on_press: Callable) -> Button:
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
