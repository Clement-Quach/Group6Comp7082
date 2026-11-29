extends PanelContainer
class_name UsageWidget
## Compact 5-minute CPU / RAM graph

@onready var tools: tool_main = get_node("/root/Main/ToolMain")

var _sub_id := -1
var _graph: UsageGraph
var _cpu_chip: MetricsPanel.Chip
var _ram_chip: MetricsPanel.Chip
var _alert_label: Label
var _error_label: Label


func _ready() -> void:
	_build_ui()
	_set_anomaly_visible(false, "")
	_set_error_message("")

	_sub_id = tools.subscribeToMetrics(_refresh, Callable(), _refresh_status)
	_refresh(OK)
	_refresh_status(OK)


func _exit_tree() -> void:
	if _sub_id != -1 and is_instance_valid(tools):
		tools.unsubscribeFromMetrics(_sub_id)
		_sub_id = -1


func _build_ui() -> void:
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 4)
	add_child(vb)

	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 10)
	vb.add_child(top)

	_cpu_chip = MetricsPanel.Chip.new(UsageGraph.CPU_COLOR, "CPU --")
	_ram_chip = MetricsPanel.Chip.new(UsageGraph.RAM_COLOR, "RAM --")

	_alert_label = Label.new()
	_alert_label.text = "!"
	_alert_label.add_theme_color_override("font_color", UsageGraph.BAD_COLOR)
	_alert_label.add_theme_font_size_override("font_size", 16)
	_alert_label.size = (Vector2(32,32))
	_alert_label.mouse_filter = Control.MOUSE_FILTER_PASS

	_error_label = Label.new()
	_error_label.add_theme_color_override("font_color", UsageGraph.BAD_COLOR)
	_error_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_error_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	for child in [_cpu_chip, _ram_chip, _alert_label, _error_label, spacer]:
		top.add_child(child)

	_graph = UsageGraph.new()
	_graph.max_points = PerformanceMetrics.SHORT_CAP
	_graph.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_graph.bottom_margin = 20.0
	vb.add_child(_graph)


func _set_anomaly_visible(active: bool, message: String) -> void:
	if not is_instance_valid(_alert_label):
		return
	_alert_label.visible = active
	_alert_label.tooltip_text = message if active else ""


func _set_error_message(message: String) -> void:
	if not is_instance_valid(_error_label):
		return
	var has_err := not message.is_empty()
	_error_label.visible = has_err
	_error_label.text = message


func _refresh(err: Error = OK) -> void:
	if err != OK:
		_set_error_message("Metrics unavailable (code %d)" % err)
		return

	_set_error_message("")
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
	if err != OK:
		_set_anomaly_visible(false, "")
		_set_error_message("Status check failed (code %d)" % err)
		return

	var status: Dictionary = tools.getMetricStatus()
	var state := str(status.get("state", ""))
	if state == "error":
		_set_anomaly_visible(false, "")
		_set_error_message("Performance sampler stopped due to errors")
		return

	_set_error_message("")
	if state == "suspicious":
		var reason := str(status.get("reason", "Anomalous CPU/RAM usage detected"))
		_set_anomaly_visible(true, reason)
	else:
		_set_anomaly_visible(false, "")
