extends PanelContainer
class_name UsageWidget
## Compact 5-minute CPU / RAM graph

@onready var tools: tool_main = get_node_or_null("/root/Main/ToolMain")

var _sub_id := -1
var _parent_header: UIPanelHeader
var _header_items: Array[Control] = []
var _graph: UsageGraph
var _cpu_chip: MetricsPanel.Chip
var _ram_chip: MetricsPanel.Chip
var _alert_label: Label
var _error_label: Label
var _sample_error := ""
var _status_error := ""


func _has_live_tools() -> bool:
	return not Engine.is_editor_hint() and tools != null and is_instance_valid(tools)


func _find_parent_header() -> UIPanelHeader:
	var ancestor := get_parent()
	while ancestor != null:
		if ancestor is UIPanelHeader:
			return ancestor as UIPanelHeader
		ancestor = ancestor.get_parent()
	return null


func _ready() -> void:
	_build_ui()
	_set_anomaly_visible(false, "")
	_sync_error_display()

	if not _has_live_tools():
		_status_error = "Metrics tools not found"
		_sync_error_display()
		return

	_sub_id = tools.subscribeToMetrics(_refresh, Callable(), _refresh_status)
	_refresh(OK)
	_refresh_status(OK)


func _exit_tree() -> void:
	if _sub_id != -1 and is_instance_valid(tools):
		tools.unsubscribeFromMetrics(_sub_id)
		_sub_id = -1

	for item in _header_items:
		if is_instance_valid(item):
			var p := item.get_parent()
			if p != null:
				p.remove_child(item)
			item.queue_free()
	_header_items.clear()
	_parent_header = null


func _build_ui() -> void:
	_parent_header = _find_parent_header()

	_cpu_chip = MetricsPanel.Chip.new(UsageGraph.CPU_COLOR, "CPU --")
	_cpu_chip.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_header_items.append(_cpu_chip)

	_ram_chip = MetricsPanel.Chip.new(UsageGraph.RAM_COLOR, "RAM --")
	_ram_chip.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_header_items.append(_ram_chip)

	_alert_label = Label.new()
	_alert_label.text = "!"
	_alert_label.add_theme_color_override("font_color", UsageGraph.BAD_COLOR)
	_alert_label.add_theme_font_size_override("font_size", 16)
	_alert_label.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_alert_label.mouse_filter = Control.MOUSE_FILTER_PASS
	_header_items.append(_alert_label)

	if _parent_header != null:
		_parent_header._build_once()
		_parent_header.title = "Usage"
		_parent_header.header_separation_override = 10
		_parent_header.add_next_to_title(_alert_label)
		_parent_header.add_to_right(_cpu_chip)
		_parent_header.add_to_right(_ram_chip)
	else:
		push_warning("UsageWidget requires a parent UIPanelHeader in its ancestor hierarchy.")

	if _graph == null or not is_instance_valid(_graph):
		_graph = UsageGraph.new()
		_graph.max_points = PerformanceMetrics.SHORT_CAP
		_graph.bottom_margin = 20.0
		_graph.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_graph.size_flags_vertical = Control.SIZE_EXPAND_FILL
		add_child(_graph)

	if _error_label == null or not is_instance_valid(_error_label):
		_error_label = Label.new()
		_error_label.add_theme_color_override("font_color", UsageGraph.BAD_COLOR)
		_error_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_error_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_error_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		_error_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_error_label.size_flags_vertical = Control.SIZE_EXPAND_FILL
		add_child(_error_label)


func _set_anomaly_visible(active: bool, message: String) -> void:
	if not is_instance_valid(_alert_label):
		return
	_alert_label.visible = active
	_alert_label.tooltip_text = message if active else ""


func _sync_error_display() -> void:
	var message := _status_error if not _status_error.is_empty() else _sample_error
	var has_err := not message.is_empty()

	if is_instance_valid(_error_label):
		_error_label.visible = has_err
		_error_label.text = message
		_error_label.tooltip_text = message if has_err else ""

	if is_instance_valid(_graph):
		_graph.visible = not has_err


func _refresh(err: Error = OK) -> void:
	if not _has_live_tools():
		return
	if err != OK:
		_sample_error = "Metrics unavailable (code %d)" % err
		_sync_error_display()
		return

	_sample_error = ""
	_sync_error_display()
	var samples: Array = tools.getShortMetricSamples()
	_graph.set_samples(samples)

	if not samples.is_empty():
		var last: Dictionary = samples[samples.size() - 1]
		_cpu_chip.set_text("CPU %.0f%%" % float(last.get("cpu", 0.0)))
		_ram_chip.set_text("RAM %.0f%%" % float(last.get("ram", 0.0)))
	else:
		_cpu_chip.set_text("CPU --")
		_ram_chip.set_text("RAM --")


func _refresh_status(err: Error = OK) -> void:
	if not _has_live_tools():
		return
	if err != OK:
		_set_anomaly_visible(false, "")
		_status_error = "Status check fataly failed (code %d)" % err
		_sync_error_display()
		return

	var status: Dictionary = tools.getMetricStatus()
	var state := str(status.get("state", ""))
	if state == "error":
		_set_anomaly_visible(false, "")
		_status_error = "Performance sampler stopped due to errors"
		_sync_error_display()
		return

	_status_error = ""
	_sync_error_display()
	if state == "suspicious":
		var reason := str(status.get("reason", "Anomalous CPU/RAM usage detected"))
		_set_anomaly_visible(true, reason)
	else:
		_set_anomaly_visible(false, "")
