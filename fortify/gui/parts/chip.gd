@tool
extends HBoxContainer
class_name MetricChip
## Colored status dot paired with a tinted metric label.

@export var text: String = "":
	set(value):
		text = value
		if is_instance_valid(_label):
			_label.text = text

@export var accent_color: Color = Color.WHITE:
	set(value):
		accent_color = value
		_apply_color()

var _dot: ColorRect
var _label: Label


func _init(color: Color = Color.WHITE, initial_text: String = "") -> void:
	add_theme_constant_override(&"separation", 4)
	size_flags_horizontal = Control.SIZE_SHRINK_BEGIN

	_dot = ColorRect.new()
	_dot.custom_minimum_size = Vector2(8, 8)
	_dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_dot)

	_label = Label.new()
	_label.mouse_filter = Control.MOUSE_FILTER_PASS
	add_child(_label)

	accent_color = color
	text = initial_text


func _ready() -> void:
	if is_instance_valid(_label):
		_label.text = text
	_apply_color()


func _apply_color() -> void:
	if is_instance_valid(_dot):
		_dot.color = accent_color
	if is_instance_valid(_label):
		_label.add_theme_color_override(&"font_color", accent_color)


func set_text(value: String) -> void:
	text = value


func set_color(value: Color) -> void:
	accent_color = value


func set_tooltip(value: String) -> void:
	tooltip_text = value
	if is_instance_valid(_label):
		_label.tooltip_text = value
