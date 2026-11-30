@tool
extends MetricsPanel
class_name AnomalyPanel

var _status_pill: PanelContainer
var _status_lbl: Label
var _note_lbl: Label
var _accept_btn: Button
var _cards := {}


class MetricCard extends PanelContainer:
	var _badge_pill: PanelContainer
	var _badge: Label
	var _value: Label
	var _over: Label
	var _detail: Label

	func _init(title: String, accent: Color) -> void:
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		size_flags_vertical = Control.SIZE_EXPAND_FILL

		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(1, 1, 1, 0.05)
		sb.set_corner_radius_all(6)
		sb.border_width_left = 3
		sb.border_color = accent
		sb.content_margin_left = 10.0
		sb.content_margin_right = 8.0
		sb.content_margin_top = 3.0
		sb.content_margin_bottom = 3.0
		add_theme_stylebox_override("panel", sb)

		var col := VBoxContainer.new()
		col.add_theme_constant_override("separation", 5)
		add_child(col)

		var top := HBoxContainer.new()
		top.add_theme_constant_override("separation", 8)
		col.add_child(top)

		var name_lbl := Label.new()
		name_lbl.text = title
		name_lbl.add_theme_font_size_override("font_size", 13)
		name_lbl.add_theme_color_override("font_color", accent)
		top.add_child(name_lbl)

		var avg_lbl := Label.new()
		avg_lbl.text = "recent avg"
		avg_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		avg_lbl.add_theme_font_size_override("font_size", 10)
		avg_lbl.add_theme_color_override("font_color", Color(1, 1, 1, 0.45))
		top.add_child(avg_lbl)

		_badge_pill = PanelContainer.new()
		_badge_pill.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		_badge_pill.visible = false
		top.add_child(_badge_pill)

		_badge = Label.new()
		_badge.add_theme_font_size_override("font_size", 10)
		_badge_pill.add_child(_badge)

		var mid := HBoxContainer.new()
		mid.add_theme_constant_override("separation", 8)
		col.add_child(mid)

		_value = Label.new()
		_value.add_theme_font_size_override("font_size", 20)
		mid.add_child(_value)

		_over = Label.new()
		_over.size_flags_vertical = Control.SIZE_SHRINK_END
		_over.add_theme_font_size_override("font_size", 11)
		_over.add_theme_color_override("font_color", UsageGraph.BAD_COLOR)
		mid.add_child(_over)

		_detail = Label.new()
		_detail.add_theme_font_size_override("font_size", 11)
		_detail.add_theme_color_override("font_color", Color(1, 1, 1, 0.6))
		col.add_child(_detail)

		set_info({}, true)

	func _set_badge(text: String, color: Color) -> void:
		if _badge_pill == null or _badge == null:
			return
		var show := not text.is_empty()
		_badge_pill.visible = show
		if not show:
			_badge.text = ""
			_badge.remove_theme_color_override("font_color")
			_badge_pill.remove_theme_stylebox_override("panel")
			return
		_badge.text = text
		_badge.add_theme_color_override("font_color", color)
		_badge_pill.add_theme_stylebox_override("panel", MetricsPanel.pill_style(color))

	func set_info(info: Dictionary, learning: bool) -> void:
		if info.is_empty():
			_value.text = "--"
			_over.text = ""
			_detail.text = "No baseline yet, learning"
			_set_badge("", UsageGraph.WARN_COLOR)
			return

		var cur: float = float(info.get("current", 0.0))
		var base: float = float(info.get("baseline", 0.0))
		var thresh: float = float(info.get("threshold", 0.0))
		var flagged: bool = bool(info.get("suspicious", false))

		_value.text = "%.1f%%" % cur
		_detail.text = "Baseline %.1f%%     Limit %.1f%%" % [base, thresh]
		if flagged:
			_over.text = "+%.1f%% over limit" % (cur - thresh)
			_value.add_theme_color_override("font_color", UsageGraph.BAD_COLOR)
			_set_badge("HIGH", UsageGraph.BAD_COLOR)
		else:
			_over.text = ""
			_value.remove_theme_color_override("font_color")
			_set_badge("OK" if not learning else "", UsageGraph.GOOD_COLOR)


func _panel_title() -> String:
	return "Anomaly Monitor"


func _left_separation() -> int:
	return 6


func _build_panel_ui(_hrow: HBoxContainer, left: VBoxContainer, _graph: UsageGraph) -> void:
	_status_pill = PanelContainer.new()
	_status_pill.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_status_lbl = Label.new()
	_status_lbl.add_theme_font_size_override("font_size", 11)
	_status_pill.add_child(_status_lbl)
	add_header_left(_status_pill)

	_note_lbl = Label.new()
	_note_lbl.clip_text = true
	_note_lbl.add_theme_font_size_override("font_size", 11)
	_note_lbl.add_theme_color_override("font_color", Color(1, 1, 1, 0.5))
	add_header_left(_note_lbl)

	_accept_btn = Button.new()
	_accept_btn.text = "Accept as Normal"
	_accept_btn.disabled = true
	_accept_btn.focus_mode = Control.FOCUS_NONE
	_accept_btn.add_theme_font_size_override("font_size", 12)
	if not _accept_btn.pressed.is_connected(_on_accept_pressed):
		_accept_btn.pressed.connect(_on_accept_pressed)
	add_header_right(_accept_btn)

	_cards["cpu"] = MetricCard.new("CPU", UsageGraph.CPU_COLOR)
	_cards["ram"] = MetricCard.new("RAM", UsageGraph.RAM_COLOR)
	left.add_child(_cards["cpu"])
	left.add_child(_cards["ram"])


func _on_tools_missing() -> void:
	_set_status("Unavailable", UsageGraph.WARN_COLOR)
	if _note_lbl != null:
		_note_lbl.text = "Metrics tools not found."
	if _accept_btn != null:
		_accept_btn.disabled = true


func _on_error(err: Error) -> void:
	_set_status("Error", UsageGraph.BAD_COLOR)
	if _note_lbl != null:
		_note_lbl.text = "Metrics unavailable (code %d)" % err
	if _accept_btn != null:
		_accept_btn.disabled = true
	if _graph != null:
		_graph.set_markers([])


func _set_status(text: String, color: Color) -> void:
	if _status_pill == null or _status_lbl == null:
		return
	_status_lbl.text = text
	_status_lbl.add_theme_color_override("font_color", color)
	_status_pill.add_theme_stylebox_override("panel", pill_style(color))


func _on_accept_pressed() -> void:
	if not _is_tool_main_ready():
		return
	ToolMain.acceptMetricsAsNormal()
	_refresh(OK)


func _on_refresh(tool_ref: tool_main) -> void:
	if not _is_tool_main_ready():
		_on_tools_missing()
		return

	var st: Dictionary = tool_ref.getMetricStatus()
	var state: String = str(st.get("state", "learning"))
	var metrics_dict: Dictionary = st.get("metrics", {})
	var samples: Array = tool_ref.getLongMetricSamples()

	if state == "error":
		_set_status("Error", UsageGraph.BAD_COLOR)
		if _note_lbl != null:
			_note_lbl.text = "Performance sampler stopped due to errors"
		if _accept_btn != null:
			_accept_btn.disabled = true
		for m in ["cpu", "ram"]:
			if _cards.has(m) and _cards[m] != null:
				_cards[m].set_info({}, false)
		if _graph != null:
			_graph.set_samples(samples)
			_graph.set_markers([])
		return

	var learning := (state != "suspicious" and state != "ok")

	if _accept_btn != null:
		_accept_btn.disabled = (state != "suspicious")

	match state:
		"suspicious":
			_set_status("ANOMALY DETECTED", UsageGraph.BAD_COLOR)
			var flagged := PackedStringArray()
			for m in ["cpu", "ram"]:
				var info: Dictionary = metrics_dict.get(m, {})
				if bool(info.get("suspicious", false)):
					flagged.append(m.to_upper())
			if _note_lbl != null:
				_note_lbl.text = "%s over limit" % " and ".join(flagged) if not flagged.is_empty() else ""
		"ok":
			_set_status("Normal", UsageGraph.GOOD_COLOR)
			if _note_lbl != null:
				_note_lbl.text = "Within limits"
		_:
			_set_status("Learning", UsageGraph.WARN_COLOR)
			if _note_lbl != null:
				_note_lbl.text = "Collecting samples (%d / %d minimum)" % [samples.size(), AnomalyDetector.MIN_RECENT_SAMPLES]

	for m in ["cpu", "ram"]:
		if _cards.has(m) and _cards[m] != null:
			_cards[m].set_info(metrics_dict.get(m, {}), learning)

	if _graph != null:
		_graph.set_samples(samples)

		var markers: Array = []
		for m in ["cpu", "ram"]:
			var info: Dictionary = metrics_dict.get(m, {})
			if info.is_empty():
				continue
			var col: Color = UsageGraph.CPU_COLOR if m == "cpu" else UsageGraph.RAM_COLOR
			var recent_avg: float = float(info.get("current", -1.0))
			var thresh: float = float(info.get("threshold", -1.0))
			if recent_avg >= 0.0:
				markers.append({"value": recent_avg, "color": col, "text": "%s recent avg %.0f%%" % [m.to_upper(), recent_avg], "style": UsageGraph.MarkerStyle.DASHED})
			if thresh >= 0.0:
				markers.append({"value": thresh, "color": col, "text": "%s limit %.0f%%" % [m.to_upper(), thresh], "style": UsageGraph.MarkerStyle.DOTTED})
		_graph.set_markers(markers)
