@tool
extends Control
class_name UsagePanel
## Detailed CPU / RAM usage and top-process table inside a scene-backed UIPanel.
##
## Combines a `ProcessTable` and an interactive `UsageGraph` inside a discovered
## `UIPanel`, supporting live updates or time-pinned snapshot inspection from
## `ToolMain` long metric samples alongside error and empty states.

const MAX_TOP_PROCS := 10
const CPU_CELL_W := 72.0
const RAM_CELL_W := 82.0
# Fixed width in pixels of the left column holding `ProcessTable`.
const LEFT_COL_WIDTH := 400.0

var _connected := false
var _panel: UIPanel
var _header_items: Array[Control] = []
var _split_body: HBoxContainer
var _left_col: VBoxContainer
var _graph: UsageGraph
var _cpu_chip: MetricChip
var _ram_chip: MetricChip
var _mode_pill: Pill
var _table: ProcessTable
var _pinned_t := -1.0


func _ready() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	if custom_minimum_size.y <= 0.0:
		custom_minimum_size.y = 140.0

	_panel = UIPanel.find_panel(self)
	if _panel != null:
		_panel.title = "Resource Usage"

	_build_ui.call_deferred()

	if not Engine.is_editor_hint():
		_setup_metrics.call_deferred()


func _exit_tree() -> void:
	_disconnect_metrics()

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
		_sync_split_rect()


func _sync_split_rect() -> void:
	if is_instance_valid(_split_body) and _split_body.get_parent() == self:
		_split_body.position = Vector2.ZERO
		_split_body.size = size


func _build_ui() -> void:
	if not is_inside_tree():
		return
	if _split_body != null and is_instance_valid(_split_body):
		return

	if _panel == null:
		_panel = UIPanel.find_panel(self)

	_mode_pill = Pill.new(UsageGraph.GOOD_COLOR, "LIVE", "", Callable())
	_mode_pill.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_mode_pill.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_mode_pill.visible = false
	_header_items.append(_mode_pill)

	_cpu_chip = MetricChip.new(UsageGraph.CPU_COLOR, "CPU --")
	_cpu_chip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_header_items.append(_cpu_chip)

	_ram_chip = MetricChip.new(UsageGraph.RAM_COLOR, "RAM --")
	_cpu_chip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_header_items.append(_ram_chip)

	if _panel != null:
		_panel.title = "Resource Usage"
		if _panel.header_left != null:
			_panel.header_left.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		_panel.add_next_to_title(_mode_pill)
		_panel.add_to_right(_cpu_chip)
		_panel.add_to_right(_ram_chip)
		if _panel.body != null:
			_panel.body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			_panel.body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	elif not Engine.is_editor_hint():
		push_warning("UsagePanel requires an ancestor UIPanel in its scene hierarchy.")

	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL

	_split_body = HBoxContainer.new()
	_split_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_split_body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_split_body.add_theme_constant_override(&"separation", 10)
	_attach_content(_split_body)

	_left_col = VBoxContainer.new()
	_left_col.custom_minimum_size.x = LEFT_COL_WIDTH
	_left_col.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_left_col.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_left_col.add_theme_constant_override(&"separation", 2)
	_split_body.add_child(_left_col)

	_table = ProcessTable.new()
	_table.max_rows = MAX_TOP_PROCS
	_table.cpu_cell_width = CPU_CELL_W
	_table.ram_cell_width = RAM_CELL_W
	_table.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_table.size_flags_vertical = Control.SIZE_EXPAND_FILL
	if not _table.sort_changed.is_connected(_on_table_sort_changed):
		_table.sort_changed.connect(_on_table_sort_changed)
	_left_col.add_child(_table)

	_graph = UsageGraph.new()
	_graph.bottom_margin = 20.0
	_graph.right_margin = 108.0
	_graph.mouse_filter = Control.MOUSE_FILTER_STOP
	_graph.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_graph.size_flags_vertical = Control.SIZE_EXPAND_FILL
	if _graph.custom_minimum_size.y <= 0.0:
		_graph.custom_minimum_size.y = 100.0
	_graph.set_selectable(true)
	if not _graph.clicked.is_connected(_on_graph_clicked):
		_graph.clicked.connect(_on_graph_clicked)
	_split_body.add_child(_graph)

	_sync_split_rect()


func _attach_content(ctrl: Control) -> void:
	if ctrl.get_parent() == null:
		add_child(ctrl)
	elif ctrl.get_parent() != self:
		ctrl.reparent(self)
	_sync_split_rect()


func _setup_metrics() -> void:
	if Engine.is_editor_hint() or not is_inside_tree():
		return

	_connect_metrics()


func _connect_metrics() -> void:
	_disconnect_metrics()
	if Engine.is_editor_hint():
		return

	ToolMain.connectMetricsUpdated(_on_metrics_updated)
	_connected = true

	if ToolMain.isMetricsUnavailable():
		_apply_error_state("Performance sampler stopped due to errors")
		return

	_refresh_long()


func _disconnect_metrics() -> void:
	if _connected and not Engine.is_editor_hint():
		ToolMain.disconnectMetricsUpdated(_on_metrics_updated)
	_connected = false


func _set_mode_pill(text: String, color: Color, clickable: bool, show_pill: bool) -> void:
	if not is_instance_valid(_mode_pill):
		return
	_mode_pill.visible = show_pill and not text.is_empty()
	_mode_pill.set_text(text)
	_mode_pill.set_color(color)
	_mode_pill.set_tooltip("Return to live" if clickable else "")
	_mode_pill.on_click = _on_live_pressed if clickable else Callable()


func _apply_error_state(message: String) -> void:
	_pinned_t = -1.0
	if is_instance_valid(_cpu_chip):
		_cpu_chip.set_text("CPU --")
	if is_instance_valid(_ram_chip):
		_ram_chip.set_text("RAM --")
	_set_mode_pill("Error", UsageGraph.BAD_COLOR, false, true)
	if is_instance_valid(_table):
		_table.set_empty_message(message)
		_table.set_processes([])
	if is_instance_valid(_graph):
		_graph.set_selected(-1)
		_graph.set_markers([])


func _on_table_sort_changed(_metric: String) -> void:
	if Engine.is_editor_hint() or ToolMain.isMetricsUnavailable():
		return
	_update_view(ToolMain.getLongMetricSamples())


## Pins inspection to the sample timestamp at graph index `i` and refreshes view.
##
## No-ops in editor mode, when metrics are unavailable, or when `i` is out of
## range of `ToolMain.getLongMetricSamples()`; sets `_pinned_t` to `samples[i]["t"]`
## and calls `_update_view`.
func _on_graph_clicked(i: int) -> void:
	if Engine.is_editor_hint() or ToolMain.isMetricsUnavailable():
		return
	var samples: Array[Dictionary] = ToolMain.getLongMetricSamples()
	if i < 0 or i >= samples.size():
		return
	_pinned_t = float(samples[i]["t"])
	_update_view(samples)


func _on_live_pressed() -> void:
	_pinned_t = -1.0
	if Engine.is_editor_hint() or ToolMain.isMetricsUnavailable():
		return
	_update_view(ToolMain.getLongMetricSamples())


func _on_metrics_updated(channel: String, err: Error) -> void:
	if Engine.is_editor_hint():
		return
	if err != OK or ToolMain.isMetricsUnavailable():
		_apply_error_state("Performance sampler stopped due to errors")
		return

	if channel == "long":
		_refresh_long()
	elif channel == "status":
		_update_view(ToolMain.getLongMetricSamples())


func _refresh_long() -> void:
	if Engine.is_editor_hint():
		return
	if ToolMain.isMetricsUnavailable():
		_apply_error_state("Performance sampler stopped due to errors")
		return

	if is_instance_valid(_table):
		_table.set_empty_message("Collecting data...")
	var samples: Array[Dictionary] = ToolMain.getLongMetricSamples()
	if is_instance_valid(_graph):
		_graph.set_samples(samples)

		var markers: Array = []
		if not samples.is_empty():
			var last: Dictionary = samples[samples.size() - 1]
			var last_cpu := float(last.get("cpu", 0.0))
			var last_ram := float(last.get("ram", 0.0))
			markers.append({"value": last_cpu, "color": UsageGraph.CPU_COLOR, "text": "CPU %.0f%%" % last_cpu, "style": UsageGraph.MarkerStyle.LABEL_ONLY})
			markers.append({"value": last_ram, "color": UsageGraph.RAM_COLOR, "text": "RAM %.0f%%" % last_ram, "style": UsageGraph.MarkerStyle.LABEL_ONLY})
		_graph.set_markers(markers)

	_update_view(samples)


## Resolves the active sample index for `samples`, honoring `_pinned_t` if found.
##
## Returns `-1` when `samples` is empty; searches backward for an entry matching
## `_pinned_t` and clears `_pinned_t` to `-1.0` if no longer present, or
## defaults to the latest sample index `samples.size() - 1`.
func _view_index(samples: Array) -> int:
	if samples.is_empty():
		return -1
	if _pinned_t >= 0.0:
		for i in range(samples.size() - 1, -1, -1):
			if float(samples[i]["t"]) == _pinned_t:
				return i
		_pinned_t = -1.0
	return samples.size() - 1


## Refreshes graph selection, chips, mode pill, and process table for `samples`.
##
## Resets chips and table and hides the mode pill when `_view_index(samples)`
## is negative; otherwise displays either a pinned snapshot badge with clock
## time or `"LIVE"` and populates `ProcessTable` from `"top_cpu"` or `"top_ram"`.
func _update_view(samples: Array) -> void:
	var idx := _view_index(samples)
	var pinned := _pinned_t >= 0.0
	if is_instance_valid(_graph):
		_graph.set_selected(idx if pinned else -1)

	if idx < 0:
		if is_instance_valid(_cpu_chip):
			_cpu_chip.set_text("CPU --")
		if is_instance_valid(_ram_chip):
			_ram_chip.set_text("RAM --")
		_set_mode_pill("", Color.WHITE, false, false)
		if is_instance_valid(_table):
			_table.set_processes([])
		return

	var s: Dictionary = samples[idx]
	var clock := UsageGraph.format_clock(float(s["t"]))
	if is_instance_valid(_cpu_chip):
		_cpu_chip.set_text("CPU %.0f%%" % float(s["cpu"]))
	if is_instance_valid(_ram_chip):
		_ram_chip.set_text("RAM %.0f%%" % float(s["ram"]))

	var mode_col := UsageGraph.WARN_COLOR if pinned else UsageGraph.GOOD_COLOR
	var mode_text := ("Snapshot  %s  ×" % clock) if pinned else "LIVE"
	_set_mode_pill(mode_text, mode_col, pinned, true)

	if is_instance_valid(_table):
		var key := "top_cpu" if _table.sort_metric == "cpu" else "top_ram"
		_table.set_processes(s.get(key, []))
