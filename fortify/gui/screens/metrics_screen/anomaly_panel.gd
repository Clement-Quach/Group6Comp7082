@tool
extends Control
class_name AnomalyPanel
## CPU / RAM anomaly monitor inside a scene-backed UIPanel.
##
## Displays a split layout with per-metric status cards (`CPU` and `RAM`) and
## a `UsageGraph` with average/limit markers, updates header status pills and
## the `"Accept as Normal"` action from `ToolMain` long/status updates, and
## renders error or learning states in `@tool` and runtime modes.

# Fixed width in pixels of the left column holding metric cards.
const LEFT_COL_WIDTH := 400.0

var _connected := false
var _panel: UIPanel
var _header_items: Array[Control] = []
var _split_body: HBoxContainer
var _left_col: VBoxContainer
var _graph: UsageGraph
var _status_pill: Pill
var _note_lbl: Label
var _accept_btn: Button
var _cards := {}


func _ready() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	if custom_minimum_size.y <= 0.0:
		custom_minimum_size.y = 140.0

	_panel = UIPanel.find_panel(self)
	if _panel != null:
		_panel.title = "Anomaly Monitor"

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

	_status_pill = Pill.new(UsageGraph.WARN_COLOR, "Learning", "", Callable())
	_status_pill.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_status_pill.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_header_items.append(_status_pill)

	_note_lbl = Label.new()
	_note_lbl.clip_text = true
	_note_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_note_lbl.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_note_lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_note_lbl.add_theme_font_size_override(&"font_size", 11)
	_note_lbl.add_theme_color_override(&"font_color", Color(1, 1, 1, 0.5))
	_header_items.append(_note_lbl)

	_accept_btn = Button.new()
	_accept_btn.text = "Accept as Normal"
	_accept_btn.disabled = true
	_accept_btn.focus_mode = Control.FOCUS_NONE
	_accept_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_accept_btn.add_theme_font_size_override(&"font_size", 12)
	if not _accept_btn.pressed.is_connected(_on_accept_pressed):
		_accept_btn.pressed.connect(_on_accept_pressed)
	_header_items.append(_accept_btn)

	if _panel != null:
		_panel.title = "Anomaly Monitor"
		if _panel.header_left != null:
			_panel.header_left.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		_panel.add_next_to_title(_status_pill)
		_panel.add_next_to_title(_note_lbl)
		_panel.add_to_right(_accept_btn)
		if _panel.body != null:
			_panel.body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			_panel.body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	elif not Engine.is_editor_hint():
		push_warning("AnomalyPanel requires an ancestor UIPanel in its scene hierarchy.")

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
	_left_col.add_theme_constant_override(&"separation", 6)
	_split_body.add_child(_left_col)

	_cards["cpu"] = _make_metric_card("CPU", UsageGraph.CPU_COLOR)
	_cards["ram"] = _make_metric_card("RAM", UsageGraph.RAM_COLOR)
	_left_col.add_child(_cards["cpu"]["root"])
	_left_col.add_child(_cards["ram"]["root"])

	_graph = UsageGraph.new()
	_graph.bottom_margin = 20.0
	_graph.right_margin = 108.0
	_graph.mouse_filter = Control.MOUSE_FILTER_STOP
	_graph.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_graph.size_flags_vertical = Control.SIZE_EXPAND_FILL
	if _graph.custom_minimum_size.y <= 0.0:
		_graph.custom_minimum_size.y = 100.0
	_split_body.add_child(_graph)

	_sync_split_rect()


func _attach_content(ctrl: Control) -> void:
	if ctrl.get_parent() == null:
		add_child(ctrl)
	elif ctrl.get_parent() != self:
		ctrl.reparent(self)
	_sync_split_rect()


func _make_metric_card(metric_title: String, accent: Color) -> Dictionary:
	var card := PanelContainer.new()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.size_flags_vertical = Control.SIZE_EXPAND_FILL

	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(1, 1, 1, 0.05)
	sb.set_corner_radius_all(6)
	sb.border_width_left = 3
	sb.border_color = accent
	sb.content_margin_left = 10.0
	sb.content_margin_right = 8.0
	sb.content_margin_top = 3.0
	sb.content_margin_bottom = 3.0
	card.add_theme_stylebox_override(&"panel", sb)

	var col := VBoxContainer.new()
	col.add_theme_constant_override(&"separation", 5)
	card.add_child(col)

	var top := HBoxContainer.new()
	top.add_theme_constant_override(&"separation", 8)
	col.add_child(top)

	var name_lbl := Label.new()
	name_lbl.text = metric_title
	name_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	name_lbl.add_theme_font_size_override(&"font_size", 13)
	name_lbl.add_theme_color_override(&"font_color", accent)
	top.add_child(name_lbl)

	var avg_lbl := Label.new()
	avg_lbl.text = "recent avg"
	avg_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	avg_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	avg_lbl.add_theme_font_size_override(&"font_size", 10)
	avg_lbl.add_theme_color_override(&"font_color", Color(1, 1, 1, 0.45))
	top.add_child(avg_lbl)

	var badge_pill := Pill.new(UsageGraph.WARN_COLOR, "", "", Callable())
	badge_pill.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	badge_pill.visible = false
	top.add_child(badge_pill)

	var mid := HBoxContainer.new()
	mid.add_theme_constant_override(&"separation", 8)
	col.add_child(mid)

	var value_lbl := Label.new()
	value_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	value_lbl.add_theme_font_size_override(&"font_size", 20)
	mid.add_child(value_lbl)

	var over_lbl := Label.new()
	over_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	over_lbl.size_flags_vertical = Control.SIZE_SHRINK_END
	over_lbl.add_theme_font_size_override(&"font_size", 11)
	over_lbl.add_theme_color_override(&"font_color", UsageGraph.BAD_COLOR)
	mid.add_child(over_lbl)

	var detail_lbl := Label.new()
	detail_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	detail_lbl.add_theme_font_size_override(&"font_size", 11)
	detail_lbl.add_theme_color_override(&"font_color", Color(1, 1, 1, 0.6))
	col.add_child(detail_lbl)

	var entry := {
		"root": card,
		"badge": badge_pill,
		"value": value_lbl,
		"over": over_lbl,
		"detail": detail_lbl,
	}
	_update_card(entry, {}, true)
	return entry


func _set_card_badge(badge_pill: Pill, text: String, color: Color) -> void:
	if not is_instance_valid(badge_pill):
		return
	var show := not text.is_empty()
	badge_pill.visible = show
	if not show:
		badge_pill.set_text("")
		return
	badge_pill.set_text(text)
	badge_pill.set_color(color)


func _update_card(entry: Dictionary, info: Dictionary, learning: bool) -> void:
	var value_lbl: Label = entry.get("value")
	var over_lbl: Label = entry.get("over")
	var detail_lbl: Label = entry.get("detail")
	var badge_pill: Pill = entry.get("badge")

	if info.is_empty():
		if is_instance_valid(value_lbl):
			value_lbl.text = "--"
			value_lbl.remove_theme_color_override(&"font_color")
		if is_instance_valid(over_lbl):
			over_lbl.text = ""
		if is_instance_valid(detail_lbl):
			detail_lbl.text = "No baseline yet, learning"
		_set_card_badge(badge_pill, "", UsageGraph.WARN_COLOR)
		return

	var cur := float(info.get("current", 0.0))
	var base := float(info.get("baseline", 0.0))
	var thresh := float(info.get("threshold", 0.0))
	var flagged := bool(info.get("suspicious", false))

	if is_instance_valid(value_lbl):
		value_lbl.text = "%.1f%%" % cur
	if is_instance_valid(detail_lbl):
		detail_lbl.text = "Baseline %.1f%%     Limit %.1f%%" % [base, thresh]

	if flagged:
		if is_instance_valid(over_lbl):
			over_lbl.text = "+%.1f%% over limit" % (cur - thresh)
		if is_instance_valid(value_lbl):
			value_lbl.add_theme_color_override(&"font_color", UsageGraph.BAD_COLOR)
		_set_card_badge(badge_pill, "HIGH", UsageGraph.BAD_COLOR)
	else:
		if is_instance_valid(over_lbl):
			over_lbl.text = ""
		if is_instance_valid(value_lbl):
			value_lbl.remove_theme_color_override(&"font_color")
		_set_card_badge(badge_pill, "OK" if not learning else "", UsageGraph.GOOD_COLOR)


func _setup_metrics() -> void:
	if Engine.is_editor_hint() or not is_inside_tree():
		return

	if not _connected:
		ToolMain.connectMetricsUpdated(_on_metrics_updated)
		_connected = true

	if ToolMain.isMetricsUnavailable():
		_on_error(ERR_UNAVAILABLE)
		return

	_refresh_panel()


## Sets the panel into an error state, disables acceptance, and clears cards/graph.
##
## Updates `_status_pill` to `"Error"` with `UsageGraph.BAD_COLOR`, shows the
## error code in `_note_lbl`, disables `_accept_btn`, resets CPU and RAM cards
## to empty non-learning state, and clears `_graph` markers.
func _on_error(err: Error) -> void:
	_set_status("Error", UsageGraph.BAD_COLOR)
	if is_instance_valid(_note_lbl):
		_note_lbl.text = "Metrics unavailable (code %d)" % err
	if is_instance_valid(_accept_btn):
		_accept_btn.disabled = true
	for m in ["cpu", "ram"]:
		if _cards.has(m):
			_update_card(_cards[m], {}, false)
	if is_instance_valid(_graph):
		_graph.set_markers([])


func _set_status(text: String, color: Color) -> void:
	if not is_instance_valid(_status_pill):
		return
	_status_pill.set_text(text)
	_status_pill.set_color(color)


func _on_accept_pressed() -> void:
	if Engine.is_editor_hint() or ToolMain.isMetricsUnavailable():
		return
	ToolMain.acceptMetricsAsNormal()
	_refresh_panel()


## Handles `"long"` and `"status"` metric updates or transitions to error state.
##
## No-ops in editor mode; calls `_on_error` when `err != OK` or
## `ToolMain.isMetricsUnavailable()` is true, and refreshes the panel on
## `"long"` or `"status"` channel updates.
func _on_metrics_updated(channel: String, err: Error) -> void:
	if Engine.is_editor_hint():
		return
	if err != OK or ToolMain.isMetricsUnavailable():
		_on_error(err if err != OK else ERR_UNAVAILABLE)
		return
	if channel == "long" or channel == "status":
		_refresh_panel()


## Refreshes status pill, notes, accept button, metric cards, and graph markers.
##
## No-ops in editor mode; switches to `_on_error(ERR_UNAVAILABLE)` if metrics
## are unavailable or `status["state"] == "error"`; otherwise updates UI for
## `"suspicious"`, `"ok"`, or learning states and redraws `_graph` with recent
## average and limit markers for `cpu` and `ram`.
func _refresh_panel() -> void:
	if Engine.is_editor_hint():
		return
	if ToolMain.isMetricsUnavailable():
		_on_error(ERR_UNAVAILABLE)
		return

	var st: Dictionary = ToolMain.getMetricStatus()
	var state := str(st.get("state", "learning"))
	var metrics_dict: Dictionary = st.get("metrics", {})
	var samples: Array[Dictionary] = ToolMain.getLongMetricSamples()

	if state == "error":
		_on_error(ERR_UNAVAILABLE)
		return

	var learning := (state != "suspicious" and state != "ok")

	if is_instance_valid(_accept_btn):
		_accept_btn.disabled = (state != "suspicious")

	match state:
		"suspicious":
			_set_status("ANOMALY DETECTED", UsageGraph.BAD_COLOR)
			var flagged := PackedStringArray()
			for m in ["cpu", "ram"]:
				var info: Dictionary = metrics_dict.get(m, {})
				if bool(info.get("suspicious", false)):
					flagged.append(m.to_upper())
			if is_instance_valid(_note_lbl):
				_note_lbl.text = "%s over limit" % " and ".join(flagged) if not flagged.is_empty() else ""
		"ok":
			_set_status("Normal", UsageGraph.GOOD_COLOR)
			if is_instance_valid(_note_lbl):
				_note_lbl.text = "Within limits"
		_:
			_set_status("Learning", UsageGraph.WARN_COLOR)
			if is_instance_valid(_note_lbl):
				_note_lbl.text = "Collecting samples (%d / %d minimum)" % [samples.size(), AnomalyDetector.MIN_RECENT_SAMPLES]

	for m in ["cpu", "ram"]:
		if _cards.has(m):
			_update_card(_cards[m], metrics_dict.get(m, {}), learning)

	if is_instance_valid(_graph):
		_graph.set_samples(samples)

		var markers: Array = []
		for m in ["cpu", "ram"]:
			var info: Dictionary = metrics_dict.get(m, {})
			if info.is_empty():
				continue
			var col: Color = UsageGraph.CPU_COLOR if m == "cpu" else UsageGraph.RAM_COLOR
			var recent_avg := float(info.get("current", -1.0))
			var thresh := float(info.get("threshold", -1.0))
			if recent_avg >= 0.0:
				markers.append({"value": recent_avg, "color": col, "text": "%s recent avg %.0f%%" % [m.to_upper(), recent_avg], "style": UsageGraph.MarkerStyle.DASHED})
			if thresh >= 0.0:
				markers.append({"value": thresh, "color": col, "text": "%s limit %.0f%%" % [m.to_upper(), thresh], "style": UsageGraph.MarkerStyle.DOTTED})
		_graph.set_markers(markers)
