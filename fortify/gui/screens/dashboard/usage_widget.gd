@tool
extends Control
class_name UsageWidget
## Compact 5-minute CPU / RAM graph inside a scene-backed UIPanel.
##
## Mounts a `UsageGraph`, CPU/RAM `MetricChip` controls, and an anomaly `Pill`
## into a discovered `UIPanel` header and body, subscribing to `ToolMain`
## metric updates at runtime while displaying error states when unavailable.

var _connected := false
var _panel: UIPanel
var _header_items: Array[Control] = []
var _graph: UsageGraph
var _cpu_chip: MetricChip
var _ram_chip: MetricChip
var _anomaly_pill: Pill
var _error_label: Label
var _sample_error := ""
var _status_error := ""


func _ready() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	if custom_minimum_size.y <= 0.0:
		custom_minimum_size.y = 120.0

	_panel = UIPanel.find_panel(self)
	if _panel != null:
		_panel.title = "Usage"

	_build_ui.call_deferred()

	if not Engine.is_editor_hint():
		_setup_metrics.call_deferred()


func _exit_tree() -> void:
	if _connected and not Engine.is_editor_hint():
		ToolMain.disconnectMetricsUpdated(_on_metrics_updated)
	_connected = false

	for item in _header_items:
		if is_instance_valid(item):
			var p := item.get_parent()
			if p != null:
				p.remove_child(item)
			item.queue_free()
	_header_items.clear()
	_panel = null


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		_sync_child_rects()


func _sync_child_rects() -> void:
	var full := Rect2(Vector2.ZERO, size)
	if is_instance_valid(_graph) and _graph.get_parent() == self:
		_graph.position = full.position
		_graph.size = full.size
	if is_instance_valid(_error_label) and _error_label.get_parent() == self:
		_error_label.position = full.position
		_error_label.size = full.size


func _build_ui() -> void:
	if not is_inside_tree():
		return
	if _graph != null and is_instance_valid(_graph):
		return

	if _panel == null:
		_panel = UIPanel.find_panel(self)

	_cpu_chip = MetricChip.new(UsageGraph.CPU_COLOR, "CPU --")
	_header_items.append(_cpu_chip)

	_ram_chip = MetricChip.new(UsageGraph.RAM_COLOR, "RAM --")
	_header_items.append(_ram_chip)

	_anomaly_pill = Pill.new(
		UsageGraph.BAD_COLOR,
		"Anomaly",
		"",
		_on_anomaly_pill_clicked
	)
	_anomaly_pill.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_anomaly_pill.visible = false
	_header_items.append(_anomaly_pill)

	if _panel != null:
		_panel.title = "Usage"
		_panel.add_next_to_title(_anomaly_pill)
		_panel.add_to_right(_cpu_chip)
		_panel.add_to_right(_ram_chip)
		if _panel.body != null and get_parent() == _panel.body:
			size_flags_horizontal = Control.SIZE_EXPAND_FILL
			size_flags_vertical = Control.SIZE_EXPAND_FILL
	elif not Engine.is_editor_hint():
		push_warning("UsageWidget requires an ancestor UIPanel in its scene hierarchy.")

	_graph = UsageGraph.new()
	_graph.max_points = PerformanceMetrics.SHORT_CAP
	_graph.bottom_margin = 20.0
	_graph.mouse_filter = Control.MOUSE_FILTER_STOP
	if _graph.custom_minimum_size.y <= 0.0:
		_graph.custom_minimum_size.y = 100.0
	_attach_content(_graph)

	_error_label = Label.new()
	_error_label.add_theme_color_override(&"font_color", UsageGraph.BAD_COLOR)
	_error_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_error_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_error_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_error_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_error_label.visible = false
	_attach_content(_error_label)

	_sync_child_rects()


func _on_anomaly_pill_clicked() -> void:
	if Engine.is_editor_hint():
		return
	Navigation.navigate_to("metrics")


func _attach_content(ctrl: Control) -> void:
	if ctrl.get_parent() == null:
		add_child(ctrl)
	elif ctrl.get_parent() != self:
		ctrl.reparent(self)
	_sync_child_rects()


func _setup_metrics() -> void:
	if Engine.is_editor_hint() or not is_inside_tree():
		return

	_set_anomaly_visible(false, "")
	_sync_error_display()

	if not _connected:
		ToolMain.connectMetricsUpdated(_on_metrics_updated)
		_connected = true

	if ToolMain.isMetricsUnavailable():
		_handle_unavailable(ERR_UNAVAILABLE)
		return

	_refresh_short()
	_refresh_status()


func _set_anomaly_visible(active: bool, message: String) -> void:
	if not is_instance_valid(_anomaly_pill):
		return
	_anomaly_pill.visible = active
	_anomaly_pill.set_tooltip(message if active else "")


func _sync_error_display() -> void:
	var message := _status_error if not _status_error.is_empty() else _sample_error
	var has_err := not message.is_empty()

	if is_instance_valid(_error_label):
		_error_label.visible = has_err
		_error_label.text = message
		_error_label.tooltip_text = message if has_err else ""

	if is_instance_valid(_graph):
		_graph.visible = not has_err


## Displays an unavailable error message and clears chips, pill, and markers.
##
## Defaults `err` to `ERR_UNAVAILABLE`, hides the anomaly pill, resets CPU and
## RAM chips to `"--"`, clears graph markers, and updates `_error_label` via
## `_sync_error_display()`.
func _handle_unavailable(err: Error = ERR_UNAVAILABLE) -> void:
	_set_anomaly_visible(false, "")
	if is_instance_valid(_cpu_chip):
		_cpu_chip.set_text("CPU --")
	if is_instance_valid(_ram_chip):
		_ram_chip.set_text("RAM --")
	if is_instance_valid(_graph):
		_graph.set_markers([])
	_status_error = "Performance sampler stopped due to errors (code %d)" % err
	_sync_error_display()


## Dispatches `"short"` and `"status"` metric updates or handles errors.
##
## No-ops in editor mode; triggers `_handle_unavailable` if `err != OK` or
## `ToolMain.isMetricsUnavailable()` is true, otherwise refreshes the matching
## channel.
func _on_metrics_updated(channel: String, err: Error) -> void:
	if Engine.is_editor_hint():
		return
	if err != OK or ToolMain.isMetricsUnavailable():
		_handle_unavailable(err if err != OK else ERR_UNAVAILABLE)
		return

	match channel:
		"short":
			_refresh_short()
		"status":
			_refresh_status()


func _refresh_short() -> void:
	if Engine.is_editor_hint():
		return
	if ToolMain.isMetricsUnavailable():
		_handle_unavailable(ERR_UNAVAILABLE)
		return

	_sample_error = ""
	_sync_error_display()
	var samples: Array[Dictionary] = ToolMain.getShortMetricSamples()
	if is_instance_valid(_graph):
		_graph.set_samples(samples)

	if not samples.is_empty():
		var last: Dictionary = samples[samples.size() - 1]
		if is_instance_valid(_cpu_chip):
			_cpu_chip.set_text("CPU %.0f%%" % float(last.get("cpu", 0.0)))
		if is_instance_valid(_ram_chip):
			_ram_chip.set_text("RAM %.0f%%" % float(last.get("ram", 0.0)))
	else:
		if is_instance_valid(_cpu_chip):
			_cpu_chip.set_text("CPU --")
		if is_instance_valid(_ram_chip):
			_ram_chip.set_text("RAM --")


func _refresh_status() -> void:
	if Engine.is_editor_hint():
		return

	var status: Dictionary = ToolMain.getMetricStatus()
	var state := str(status.get("state", ""))
	if state == "error" or ToolMain.isMetricsUnavailable():
		_handle_unavailable(ERR_UNAVAILABLE)
		return

	_status_error = ""
	_sync_error_display()
	if state == "suspicious":
		var reason := str(status.get("reason", "Anomalous CPU/RAM usage detected"))
		_set_anomaly_visible(true, reason)
	else:
		_set_anomaly_visible(false, "")

	_update_baseline_markers(status)


func _update_baseline_markers(status: Dictionary) -> void:
	if not is_instance_valid(_graph):
		return

	var metrics_dict: Dictionary = status.get("metrics", {})
	var markers: Array = []
	for m in ["cpu", "ram"]:
		var info: Dictionary = metrics_dict.get(m, {})
		if info.is_empty() or not info.has("baseline"):
			continue
		var baseline := float(info.get("baseline", -1.0))
		if baseline < 0.0:
			continue
		var col: Color = UsageGraph.CPU_COLOR if m == "cpu" else UsageGraph.RAM_COLOR
		markers.append({
			"value": baseline,
			"color": col,
			"text": "",
			"style": UsageGraph.MarkerStyle.DASHED,
		})

	_graph.set_markers(markers)
