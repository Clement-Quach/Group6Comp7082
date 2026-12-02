@tool
class_name Pill
extends PanelContainer

signal clicked

const THEME_TYPE := &"Pill"

@export var text: String = "":
	set(value):
		text = value
		if is_instance_valid(_label):
			_label.text = text

@export var accent_color: Color = Color.WHITE:
	set(value):
		accent_color = value
		if is_node_ready():
			_apply_style()

@export var dynamic_tooltip: String = "":
	set(value):
		dynamic_tooltip = value
		_sync_tooltip()

var on_click: Callable = Callable():
	set(value):
		on_click = value
		_sync_interaction()

var _label: Label
var _updating := false


static func make_style(color: Color) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(color, 0.18)
	sb.border_color = Color(color, 0.7)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(9)
	sb.content_margin_left = 8.0
	sb.content_margin_right = 8.0
	sb.content_margin_top = 1.0
	sb.content_margin_bottom = 1.0
	return sb


func _init(
	initial_color: Color = Color.WHITE,
	initial_text: String = "",
	initial_tooltip: String = "",
	callback: Callable = Callable()
) -> void:
	accent_color = initial_color
	text = initial_text
	dynamic_tooltip = initial_tooltip
	on_click = callback


func _ready() -> void:
	if not is_instance_valid(_label):
		_label = Label.new()
		_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		_label.add_theme_font_size_override(&"font_size", 10)
		_label.mouse_filter = Control.MOUSE_FILTER_PASS
		add_child(_label)

	if not gui_input.is_connected(_on_gui_input):
		gui_input.connect(_on_gui_input)

	_label.text = text
	_apply_style()
	_sync_tooltip()
	_sync_interaction()


func _notification(what: int) -> void:
	if what == NOTIFICATION_THEME_CHANGED and is_node_ready() and not _updating:
		_apply_style()


func _lookup_type() -> StringName:
	return theme_type_variation if theme_type_variation != &"" else THEME_TYPE


func _apply_style() -> void:
	if _updating or not is_instance_valid(_label):
		return
	_updating = true
	add_theme_stylebox_override(&"panel", make_style(accent_color))
	_label.add_theme_font_size_override(&"font_size", 10)
	_label.add_theme_color_override(&"font_color", accent_color)
	_updating = false


func _sync_tooltip() -> void:
	if _updating:
		return
	_updating = true
	tooltip_text = dynamic_tooltip
	if is_instance_valid(_label):
		_label.tooltip_text = dynamic_tooltip
	_updating = false


func _sync_interaction() -> void:
	var has_handler := on_click.is_valid() or clicked.get_connections().size() > 0
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if has_handler else Control.CURSOR_ARROW
	mouse_filter = Control.MOUSE_FILTER_STOP if has_handler else Control.MOUSE_FILTER_PASS


func _on_gui_input(event: InputEvent) -> void:
	if Engine.is_editor_hint():
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
			var handled := false
			if on_click.is_valid():
				on_click.call()
				handled = true
			if clicked.get_connections().size() > 0:
				clicked.emit()
				handled = true
			if handled:
				accept_event()


func set_text(value: String) -> void:
	text = value


func set_tooltip(value: String) -> void:
	dynamic_tooltip = value


func set_color(value: Color) -> void:
	accent_color = value


func set_callback(callback: Callable) -> void:
	on_click = callback
