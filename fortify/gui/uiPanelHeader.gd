@tool
class_name UIPanelHeader
extends VBoxContainer

const THEME_TYPE := &"UIPanelHeader"

@export var title: String = "Section":
	set(value):
		title = value
		if _title_label != null:
			_title_label.text = title

@export var title_font_size_override: int = 0:
	set(value):
		if title_font_size_override == value:
			return
		title_font_size_override = value
		if _title_label != null:
			if title_font_size_override > 0:
				_title_label.add_theme_font_size_override(&"font_size", title_font_size_override)
			else:
				_title_label.remove_theme_font_size_override(&"font_size")

@export var header_separation_override: int = -1:
	set(value):
		if header_separation_override == value:
			return
		header_separation_override = value
		if _header_row != null:
			if header_separation_override >= 0:
				_header_row.add_theme_constant_override(&"separation", header_separation_override)
			else:
				_header_row.remove_theme_constant_override(&"separation")

@export var header_height_override: float = -1.0:
	set(value):
		if is_equal_approx(header_height_override, value):
			return
		header_height_override = value
		_apply_header_height()

@export var header_style_override: StyleBox:
	set(value):
		if header_style_override == value:
			return
		header_style_override = value
		if is_node_ready():
			_apply_theme_defaults()

@export var children_expand_by_default: bool = true:
	set(value):
		children_expand_by_default = value
		if _built and children_expand_by_default:
			_apply_default_child_expansion()

var header_left: HBoxContainer
var header_right: HBoxContainer

var _header_bar: PanelContainer
var _header_row: HBoxContainer
var _title_label: Label
var _built := false
var _syncing := false
var _reordering := false
var _expanding := false


func _init() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	_build_once()


func _ready() -> void:
	_build_once()
	_ensure_header_first()
	_apply_theme_defaults()
	if children_expand_by_default:
		_apply_default_child_expansion()


func _notification(what: int) -> void:
	if what == NOTIFICATION_CHILD_ORDER_CHANGED and _built and not _reordering:
		_ensure_header_first()
		if children_expand_by_default and not _expanding:
			_apply_default_child_expansion()
	elif what == NOTIFICATION_THEME_CHANGED and is_node_ready() and not _syncing:
		_apply_theme_defaults()


func _ensure_header_first() -> void:
	if _header_bar == null or _header_bar.get_parent() != self:
		return
	if _header_bar.get_index() != 0:
		_reordering = true
		move_child(_header_bar, 0)
		_reordering = false


func _apply_default_child_expansion() -> void:
	if _expanding:
		return
	_expanding = true
	for child in get_children():
		if child == _header_bar or not (child is Control):
			continue
		var ctrl := child as Control
		ctrl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		ctrl.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_expanding = false


func _apply_header_height() -> void:
	if _header_bar == null:
		return
	if header_height_override >= 0.0:
		_header_bar.custom_minimum_size.y = header_height_override
	elif is_node_ready() and has_theme_constant(&"header_min_height", _lookup_type()):
		_header_bar.custom_minimum_size.y = float(get_theme_constant(&"header_min_height", _lookup_type()))
	else:
		_header_bar.custom_minimum_size.y = 30.0


func _build_once() -> void:
	if _built:
		return
	_built = true

	_header_bar = PanelContainer.new()
	_header_bar.name = &"HeaderBar"
	_header_bar.visible = true
	_header_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_header_bar.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_header_bar.custom_minimum_size.y = 30.0
	add_child(_header_bar)

	_header_row = HBoxContainer.new()
	_header_row.name = &"HeaderRow"
	_header_row.visible = true
	_header_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_header_row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_header_bar.add_child(_header_row)

	_title_label = Label.new()
	_title_label.name = &"TitleLabel"
	_title_label.visible = true
	_title_label.text = title
	_title_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_header_row.add_child(_title_label)

	header_left = HBoxContainer.new()
	header_left.name = &"HeaderLeft"
	header_left.visible = true
	header_left.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_header_row.add_child(header_left)

	var spacer := Control.new()
	spacer.name = &"HeaderSpacer"
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_header_row.add_child(spacer)

	header_right = HBoxContainer.new()
	header_right.name = &"HeaderRight"
	header_right.visible = true
	header_right.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_header_row.add_child(header_right)


func _lookup_type() -> StringName:
	return theme_type_variation if theme_type_variation != &"" else THEME_TYPE


func _apply_theme_defaults() -> void:
	if _syncing or not _built:
		return
	_syncing = true

	var lookup := _lookup_type()

	if header_style_override != null:
		_header_bar.add_theme_stylebox_override(&"panel", header_style_override)
	elif has_theme_stylebox(&"header_panel", lookup):
		_header_bar.add_theme_stylebox_override(&"panel", get_theme_stylebox(&"header_panel", lookup))
	else:
		_header_bar.remove_theme_stylebox_override(&"panel")

	_apply_header_height()

	if header_separation_override >= 0:
		_header_row.add_theme_constant_override(&"separation", header_separation_override)
	elif has_theme_constant(&"header_separation", lookup):
		_header_row.add_theme_constant_override(&"separation", get_theme_constant(&"header_separation", lookup))
	else:
		_header_row.remove_theme_constant_override(&"separation")

	if title_font_size_override > 0:
		_title_label.add_theme_font_size_override(&"font_size", title_font_size_override)
	elif has_theme_font_size(&"title_font_size", lookup):
		_title_label.add_theme_font_size_override(&"font_size", get_theme_font_size(&"title_font_size", lookup))
	else:
		_title_label.remove_theme_font_size_override(&"font_size")

	if has_theme_constant(&"separation", lookup):
		add_theme_constant_override(&"separation", get_theme_constant(&"separation", lookup))
	else:
		remove_theme_constant_override(&"separation")

	_syncing = false


func add_next_to_title(control: Control) -> void:
	_build_once()
	if control != null:
		header_left.add_child(control)


func add_to_right(control: Control) -> void:
	_build_once()
	if control != null:
		header_right.add_child(control)


func add_content_nodes(controls: Array[Control], expand_fill: bool = true) -> void:
	_build_once()
	for control in controls:
		if control == null:
			continue
		if expand_fill or children_expand_by_default:
			control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			control.size_flags_vertical = Control.SIZE_EXPAND_FILL
		if control.get_parent() == null:
			add_child(control)
		elif control.get_parent() != self:
			control.reparent(self)
	_ensure_header_first()
