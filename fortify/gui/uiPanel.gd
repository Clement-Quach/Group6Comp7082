@tool
class_name UIPanel
extends PanelContainer

const THEME_TYPE := &"UIPanel"

@export var panel_style_override: StyleBox:
	set(value):
		if panel_style_override == value:
			return
		panel_style_override = value
		if is_node_ready():
			_apply_theme_defaults()

@export var padding_override: int = -1:
	set(value):
		if padding_override == value:
			return
		padding_override = value
		if is_node_ready():
			_apply_theme_defaults()

var _syncing := false


func _init() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL


func _ready() -> void:
	_apply_theme_defaults()


func _notification(what: int) -> void:
	if what == NOTIFICATION_THEME_CHANGED and is_node_ready() and not _syncing:
		_apply_theme_defaults()


func _lookup_type() -> StringName:
	return theme_type_variation if theme_type_variation != &"" else THEME_TYPE


func _apply_padding(style: StyleBox, pad: int) -> StyleBox:
	var target := style
	if target == null:
		target = StyleBoxFlat.new()
	elif target.resource_local_to_scene == false:
		target = target.duplicate()

	target.content_margin_left = pad
	target.content_margin_right = pad
	target.content_margin_top = pad
	target.content_margin_bottom = pad
	return target


func _apply_theme_defaults() -> void:
	if _syncing:
		return
	_syncing = true

	var lookup := _lookup_type()
	var base_style: StyleBox = null

	if panel_style_override != null:
		base_style = panel_style_override
	elif has_theme_stylebox(&"panel", lookup):
		base_style = get_theme_stylebox(&"panel", lookup)

	var effective_padding := -1
	if padding_override >= 0:
		effective_padding = padding_override
	elif has_theme_constant(&"padding", lookup):
		effective_padding = get_theme_constant(&"padding", lookup)

	if effective_padding >= 0:
		var padded_style := _apply_padding(base_style, effective_padding)
		add_theme_stylebox_override(&"panel", padded_style)
	elif panel_style_override != null:
		add_theme_stylebox_override(&"panel", panel_style_override)
	elif has_theme_stylebox(&"panel", lookup):
		add_theme_stylebox_override(&"panel", get_theme_stylebox(&"panel", lookup))
	else:
		remove_theme_stylebox_override(&"panel")

	_syncing = false
