@tool
class_name UIPanel
extends PanelContainer
## Styled panel container with a configurable header bar, navigation, and content slots.
##
## Applies theme styleboxes, padding, header height, title font size, and
## spacing overrides from `theme_type_variation` or `THEME_TYPE` in `@tool` and
## runtime modes, supports click navigation on the header, and exposes slot
## helpers for header and body controls.

# Fallback theme type name used when `theme_type_variation` is empty.
const THEME_TYPE := &"UIPanel"

@export var title: String = "Section":
	set(value):
		title = value
		if _title_label != null:
			_title_label.text = title

@export var show_header: bool = true:
	set(value):
		show_header = value
		if _header_bar != null:
			_header_bar.visible = show_header

@export var navigate_location: String = "":
	set(value):
		navigate_location = value
		_sync_header_cursor()

@export var padding_override: int = -1:
	set(value):
		if padding_override == value:
			return
		padding_override = value
		if is_node_ready():
			_apply_theme_defaults()

@export var header_height_override: float = -1.0:
	set(value):
		if is_equal_approx(header_height_override, value):
			return
		header_height_override = value
		if is_node_ready():
			_apply_theme_defaults()

@onready var _layout: VBoxContainer = %Layout
@onready var _header_bar: PanelContainer = %HeaderBar
@onready var _header_row: HBoxContainer = %HeaderRow
@onready var _title_label: Label = %TitleLabel
@onready var header_left: HBoxContainer = %HeaderLeft
@onready var header_right: HBoxContainer = %HeaderRight
@onready var body: VBoxContainer = %BodyContainer

var _syncing := false


## Walks up ancestors from `from` to find the nearest `UIPanel`, or `null`.
##
## Starts at `from.get_parent()` when `from` is non-null and returns `null` if
## no enclosing `UIPanel` ancestor is found.
static func find_panel(from: Node) -> UIPanel:
	var current := from.get_parent() if from != null else null
	while current != null:
		if current is UIPanel:
			return current as UIPanel
		current = current.get_parent()
	return null


func _ready() -> void:
	_title_label.text = title
	_header_bar.visible = show_header
	_header_bar.gui_input.connect(_on_header_gui_input)
	_sync_header_cursor()
	_apply_theme_defaults()


func _notification(what: int) -> void:
	if what == NOTIFICATION_THEME_CHANGED and is_node_ready() and not _syncing:
		_apply_theme_defaults()


func _lookup_type() -> StringName:
	return theme_type_variation if theme_type_variation != &"" else THEME_TYPE


func _sync_header_cursor() -> void:
	if _header_bar == null:
		return
	if navigate_location.is_empty():
		_header_bar.mouse_default_cursor_shape = Control.CURSOR_ARROW
	else:
		_header_bar.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND


func _on_header_gui_input(event: InputEvent) -> void:
	if Engine.is_editor_hint() or navigate_location.is_empty():
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
			Navigation.navigate_to(navigate_location)
			accept_event()


func _apply_theme_defaults() -> void:
	if _syncing:
		return
	_syncing = true

	var lookup := _lookup_type()

	var base_style: StyleBox = get_theme_stylebox(&"panel", lookup) if has_theme_stylebox(&"panel", lookup) else null
	var effective_padding := padding_override if padding_override >= 0 else (
		get_theme_constant(&"padding", lookup) if has_theme_constant(&"padding", lookup) else -1
	)

	if effective_padding >= 0:
		var padded := base_style.duplicate() if base_style != null else StyleBoxFlat.new()
		padded.content_margin_left = effective_padding
		padded.content_margin_right = effective_padding
		padded.content_margin_top = effective_padding
		padded.content_margin_bottom = effective_padding
		add_theme_stylebox_override(&"panel", padded)
	elif base_style != null:
		add_theme_stylebox_override(&"panel", base_style)
	else:
		remove_theme_stylebox_override(&"panel")

	if has_theme_stylebox(&"header_panel", lookup):
		_header_bar.add_theme_stylebox_override(&"panel", get_theme_stylebox(&"header_panel", lookup))
	else:
		_header_bar.remove_theme_stylebox_override(&"panel")

	if header_height_override >= 0.0:
		_header_bar.custom_minimum_size.y = header_height_override
	elif has_theme_constant(&"header_min_height", lookup):
		_header_bar.custom_minimum_size.y = float(get_theme_constant(&"header_min_height", lookup))
	else:
		_header_bar.custom_minimum_size.y = 0.0

	if has_theme_font_size(&"title_font_size", lookup):
		_title_label.add_theme_font_size_override(&"font_size", get_theme_font_size(&"title_font_size", lookup))
	else:
		_title_label.remove_theme_font_size_override(&"font_size")

	if has_theme_constant(&"header_separation", lookup):
		_header_row.add_theme_constant_override(&"separation", get_theme_constant(&"header_separation", lookup))
	else:
		_header_row.remove_theme_constant_override(&"separation")

	if _layout != null:
		if has_theme_constant(&"body_separation", lookup):
			_layout.add_theme_constant_override(&"separation", get_theme_constant(&"body_separation", lookup))
		else:
			_layout.remove_theme_constant_override(&"separation")

	_syncing = false


func add_next_to_title(control: Control) -> void:
	_attach_to(header_left, control)


func add_to_right(control: Control) -> void:
	_attach_to(header_right, control)


## Attaches `control` into `body`, optionally expanding it horizontally and vertically.
##
## No-ops when `control` is null; sets horizontal and vertical expand-fill
## size flags when `expand_fill` is true before delegating to `_attach_to`.
func add_content(control: Control, expand_fill: bool = true) -> void:
	if control == null:
		return
	if expand_fill:
		control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		control.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_attach_to(body, control)


func _attach_to(slot: Control, control: Control) -> void:
	if control == null or slot == null:
		return
	if not is_instance_valid(control) or not is_instance_valid(slot):
		return
	if control.get_parent() == null:
		slot.add_child.call_deferred(control)
	elif control.get_parent() != slot:
		control.reparent.call_deferred(slot)
