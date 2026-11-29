extends MetricsPanel
class_name AnomalyPanel

var _status_pill: Label
var _note_lbl: Label
var _accept_btn: Button
var _cards := {}


class MetricCard extends PanelContainer:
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

		_badge = Label.new()
		_badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		_badge.add_theme_font_size_override("font_size", 10)
		top.add_child(_badge)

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
		_badge.visible = not text.is_empty()
		if text.is_empty():
			return
		_badge.text = text
		_badge.add_theme_color_override("font_color", color)
		_badge.add_theme_stylebox_override("normal", MetricsPanel.pill_style(color))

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


func _build_panel_ui(hrow: HBoxContainer, left: VBoxContainer, _graph: UsageGraph) -> void:
	_status_pill = Label.new()
	_status_pill.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_status_pill.add_theme_font_size_override("font_size", 11)
	hrow.add_child(_status_pill)

	_note_lbl = Label.new()
	_note_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_note_lbl.clip_text = true
	_note_lbl.add_theme_font_size_override("font_size", 11)
	_note_lbl.add_theme_color_override("font_color", Color(1, 1, 1, 0.5))
	hrow.add_child(_note_lbl)

	_accept_btn = Button.new()
	_accept_btn.text = "Accept as Normal"
	_accept_btn.disabled = true
	_accept_btn.focus_mode = Control.FOCUS_NONE
	_accept_btn.add_theme_font_size_override("font_size", 12)
	_accept_btn.pressed.connect(_on_accept_pressed)
	hrow.add_child(_accept_btn)

	_cards["cpu"] = MetricCard.new("CPU", UsageGraph.CPU_COLOR)
	_cards["ram"] = MetricCard.new("RAM", UsageGraph.RAM_COLOR)
	left.add_child(_cards["cpu"])
	left.add_child(_cards["ram"])


func _on_tools_missing() -> void:
	_set_status("Unavailable", UsageGraph.WARN_COLOR)
	_note_lbl.text = "Metrics tools not found."


func _set_status(text: String, color: Color) -> void:
	_status_pill.text = text
	_status_pill.add_theme_color_override("font_color", color)
	_status_pill.add_theme_stylebox_override("normal", pill_style(color))


func _on_accept_pressed() -> void:
	tools.acceptMetricsAsNormal()
	_refresh(OK)


func _on_refresh(_tool_main: tool_main) -> void:
	var st: Dictionary = tools.getMetricStatus()
	var state: String = str(st.get("state", "learning"))
	var metrics_dict: Dictionary = st.get("metrics", {})
	var learning := (state != "suspicious" and state != "ok")

	_accept_btn.disabled = (state != "suspicious")

	var samples: Array = tools.getLongMetricSamples()

	match state:
		"suspicious":
			_set_status("ANOMALY DETECTED", UsageGraph.BAD_COLOR)
			var flagged := PackedStringArray()
			for m in ["cpu", "ram"]:
				var info: Dictionary = metrics_dict.get(m, {})
				if bool(info.get("suspicious", false)):
					flagged.append(m.to_upper())
			_note_lbl.text = "%s over limit" % " and ".join(flagged) if not flagged.is_empty() else ""
		"ok":
			_set_status("Normal", UsageGraph.GOOD_COLOR)
			_note_lbl.text = "Within limits"
		_:
			_set_status("Learning", UsageGraph.WARN_COLOR)
			_note_lbl.text = "Collecting samples (%d / %d minimum)" % [samples.size(), AnomalyDetector.MIN_RECENT_SAMPLES]

	for m in ["cpu", "ram"]:
		_cards[m].set_info(metrics_dict.get(m, {}), learning)

	_graph.set_samples(samples)

	var markers: Array = []
	for m in ["cpu", "ram"]:
		var info: Dictionary = metrics_dict.get(m, {})
		var col: Color = UsageGraph.CPU_COLOR if m == "cpu" else UsageGraph.RAM_COLOR
		var base: float = float(info.get("baseline", -1.0))
		var thresh: float = float(info.get("threshold", -1.0))
		if base >= 0.0:
			markers.append({"value": base, "color": col, "text": "%s baseline %.0f%%" % [m.to_upper(), base], "style": UsageGraph.MarkerStyle.DASHED})
		if thresh >= 0.0:
			markers.append({"value": thresh, "color": col, "text": "%s limit %.0f%%" % [m.to_upper(), thresh], "style": UsageGraph.MarkerStyle.DOTTED})
	_graph.set_markers(markers)
