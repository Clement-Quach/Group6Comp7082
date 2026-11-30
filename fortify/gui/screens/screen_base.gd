@tool
class_name ScreenBase
extends PanelContainer

const THEME_TYPE := &"ScreenBase"

@export var panel_style_override: StyleBox:
	set(value):
		if panel_style_override == value:
			return
		panel_style_override = value
		if is_node_ready():
			_apply_theme_stylebox()

var _syncing := false


func _ready() -> void:
	_apply_theme_stylebox()


func _notification(what: int) -> void:
	if what == NOTIFICATION_THEME_CHANGED and is_node_ready() and not _syncing:
		_apply_theme_stylebox()


func _apply_theme_stylebox() -> void:
	if _syncing:
		return
	_syncing = true

	var lookup := theme_type_variation if theme_type_variation != &"" else THEME_TYPE
	if panel_style_override != null:
		add_theme_stylebox_override(&"panel", panel_style_override)
	elif has_theme_stylebox(&"panel", lookup):
		add_theme_stylebox_override(&"panel", get_theme_stylebox(&"panel", lookup))
	else:
		remove_theme_stylebox_override(&"panel")

	_syncing = false
