@tool
extends VBoxContainer
class_name MetricsPanel
## Shared base class and UI helpers for panels backed by global `ToolMain` metrics.

const LEFT_COL_WIDTH := 400.0

var _sub_id := -1
var _parent_header: UIPanelHeader
var _header_items: Array[Control] = []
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


func _init() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL


func _is_tool_main_ready() -> bool:
	if Engine.is_editor_hint():
		return false
	return ToolMain != null and is_instance_valid(ToolMain) and ToolMain.has_method("subscribeToMetrics")


func _find_parent_header() -> UIPanelHeader:
	var ancestor := get_parent()
	while ancestor != null:
		if ancestor is UIPanelHeader:
			return ancestor as UIPanelHeader
		ancestor = ancestor.get_parent()
	return null


func add_header_left(control: Control, v_align: Control.SizeFlags = Control.SIZE_SHRINK_CENTER) -> void:
	if control == null:
		return
	control.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	control.size_flags_vertical = v_align
	_header_items.append(control)
	if _parent_header != null and is_instance_valid(_parent_header):
		_parent_header.add_next_to_title(control)


func add_header_right(control: Control, v_align: Control.SizeFlags = Control.SIZE_SHRINK_CENTER) -> void:
	if control == null:
		return
	control.size_flags_vertical = v_align
	_header_items.append(control)
	if _parent_header != null and is_instance_valid(_parent_header):
		_parent_header.add_to_right(control)


func _configure_parent_header() -> void:
	_parent_header = _find_parent_header()
	if _parent_header == null:
		push_warning("MetricsPanel requires a parent UIPanelHeader in its ancestor hierarchy.")
		return

	_parent_header._build_once()
	_parent_header.title = _panel_title()
	if _parent_header.title_font_size_override <= 0:
		_parent_header.title_font_size_override = 15
	if _parent_header.header_separation_override < 0:
		_parent_header.header_separation_override = 12
	if _parent_header.header_left != null:
		_parent_header.header_left.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN


func _ready() -> void:
	add_theme_constant_override("separation", 4)
	_configure_parent_header()
	_build_body()

	var header_row: HBoxContainer = null
	if _parent_header != null and is_instance_valid(_parent_header):
		header_row = _parent_header._header_row
	_build_panel_ui(header_row, _left_col, _graph)

	if not _is_tool_main_ready():
		_on_tools_missing()
		return

	_sub_id = ToolMain.subscribeToMetrics(Callable(), _refresh, _refresh_status)
	_refresh(OK)
	_refresh_status(OK)


func _exit_tree() -> void:
	if _sub_id != -1 and _is_tool_main_ready() and ToolMain.has_method("unsubscribeFromMetrics"):
		ToolMain.unsubscribeFromMetrics(_sub_id)
	_sub_id = -1

	for item in _header_items:
		if is_instance_valid(item):
			var p := item.get_parent()
			if p != null:
				p.remove_child(item)
			item.queue_free()
	_header_items.clear()
	_parent_header = null


func _build_body() -> void:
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
	if not _is_tool_main_ready():
		return
	if err != OK:
		_on_error(err)
		return
	_on_refresh(ToolMain)


func _refresh_status(err: Error = OK) -> void:
	if not _is_tool_main_ready():
		return
	if err != OK:
		_on_error(err)
		return
	_on_status_changed(ToolMain)


func _on_error(_err: Error) -> void:
	pass

func _on_tools_missing() -> void:
	pass

func _panel_title() -> String:
	return "Metrics"

func _left_separation() -> int:
	return 4


func _build_panel_ui(_header_row: HBoxContainer, _left_col: VBoxContainer, _graph: UsageGraph) -> void:
	pass

func _on_refresh(tool_ref: tool_main) -> void:
	pass

func _on_status_changed(tool_ref: tool_main) -> void:
	pass
