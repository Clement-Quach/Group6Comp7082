extends VBoxContainer
class_name MetricsPanel
## Shared base class and UI helpers for panels backed by ToolMain metrics.

const LEFT_COL_WIDTH := 400.0

@onready var tools: tool_main = get_node_or_null("/root/Main/ToolMain")

var _sub_id := -1
var _header_row: HBoxContainer
var _left_col: VBoxContainer
var _graph: UsageGraph

class Chip extends HBoxContainer:
	var _label: Label

	func _init(color: Color, text := "") -> void:
		add_theme_constant_override("separation", 4)

		var dot := ColorRect.new()
		dot.color = color
		dot.custom_minimum_size = Vector2(8, 8)
		dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		add_child(dot)

		_label = Label.new()
		_label.text = text
		_label.add_theme_color_override("font_color", color)
		add_child(_label)

	func set_text(text: String) -> void:
		_label.text = text


static func make_header(title: String) -> PanelContainer:
	var pc := PanelContainer.new()
	pc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pc.custom_minimum_size.y = 30.0

	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(1, 1, 1, 0.06)
	sb.set_corner_radius_all(6)
	sb.content_margin_left = 10.0
	sb.content_margin_right = 6.0
	sb.content_margin_top = 2.0
	sb.content_margin_bottom = 2.0
	pc.add_theme_stylebox_override("panel", sb)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	pc.add_child(row)

	var title_lbl := Label.new()
	title_lbl.text = title
	title_lbl.add_theme_font_size_override("font_size", 15)
	row.add_child(title_lbl)

	return pc


static func pill_style(color: Color) -> StyleBoxFlat:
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


func _ready() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_theme_constant_override("separation", 4)

	_build_skeleton()
	_build_panel_ui(_header_row, _left_col, _graph)

	_sub_id = tools.subscribeToMetrics(Callable(), _refresh, _refresh_status)
	_refresh(OK)
	_refresh_status(OK)


func _exit_tree() -> void:
	if _sub_id != -1 and is_instance_valid(tools):
		tools.unsubscribeFromMetrics(_sub_id)
		_sub_id = -1


func _build_skeleton() -> void:
	var header := make_header(_panel_title())
	_header_row = header.get_child(0) as HBoxContainer
	add_child(header)

	var body := HBoxContainer.new()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 10)
	add_child(body)

	_left_col = VBoxContainer.new()
	_left_col.custom_minimum_size.x = LEFT_COL_WIDTH
	_left_col.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_left_col.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_left_col.add_theme_constant_override("separation", _left_separation())
	body.add_child(_left_col)

	_graph = UsageGraph.new()
	_graph.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_graph.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_graph.bottom_margin = 20.0
	_graph.right_margin = 108.0
	body.add_child(_graph)


func _refresh(err: Error = OK) -> void:
	if err != OK:
		_on_error(err)
		return
	_on_refresh(tools)


func _refresh_status(err: Error = OK) -> void:
	if err != OK:
		_on_error(err)
		return
	_on_status_changed(tools)


func _on_error(_err: Error) -> void:
	pass

func _panel_title() -> String:
	return "Metrics"

func _left_separation() -> int:
	return 4


func _build_panel_ui(_header_row: HBoxContainer, _left_col: VBoxContainer, _graph: UsageGraph) -> void:
	pass

func _on_refresh(_tool_main: tool_main) -> void:
	pass

func _on_status_changed(_tool_main: tool_main) -> void:
	pass
