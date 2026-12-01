@tool
extends MetricsPanel
class_name UsagePanel

const MAX_TOP_PROCS := 10
const CPU_CELL_W := 72.0
const RAM_CELL_W := 82.0

var _cpu_chip: Chip
var _ram_chip: Chip
var _mode_pill: PanelContainer
var _mode_lbl: Label
var _scroll: ScrollContainer
var _sb_spacer: Control
var _empty_lbl: Label
var _sort_btns := {}
var _rows: Array[ProcRow] = []
var _sort_metric := "cpu"
var _pinned_t := -1.0


class BarCell extends Control:
	const BAR_HEIGHT := 16.0
	const FONT_SIZE := 11
	const MIN_BAR_W := 2.0
	const TEXT_PAD_R := 5.0

	var _frac := 0.0
	var _text := ""
	var _color := Color.WHITE
	var _strong := false
	var _bg := StyleBoxFlat.new()
	var _fill := StyleBoxFlat.new()

	func _init(w: float) -> void:
		custom_minimum_size = Vector2(w, BAR_HEIGHT)
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		_bg.bg_color = Color(1, 1, 1, 0.06)
		_bg.set_corner_radius_all(3)
		_fill.set_corner_radius_all(3)

	func set_cell(frac: float, text: String, color: Color, strong: bool) -> void:
		_frac = clampf(frac, 0.0, 1.0)
		_text = text
		_color = color
		_strong = strong
		queue_redraw()

	func _draw() -> void:
		draw_style_box(_bg, Rect2(Vector2.ZERO, size))
		var fw := size.x * _frac
		if fw >= MIN_BAR_W:
			_fill.bg_color = Color(_color, 0.42 if _strong else 0.20)
			draw_style_box(_fill, Rect2(0, 0, fw, size.y))

		var font := get_theme_default_font()
		var base_y := (size.y + font.get_ascent(FONT_SIZE) - font.get_descent(FONT_SIZE)) * 0.5
		var col := Color(1, 1, 1, 0.95 if _strong else 0.7)
		draw_string(font, Vector2(0, base_y), _text, HORIZONTAL_ALIGNMENT_RIGHT,
				size.x - TEXT_PAD_R, FONT_SIZE, col)


class ProcRow extends PanelContainer:
	var _rank: Label
	var _name: Label
	var _cpu_cell: BarCell
	var _ram_cell: BarCell

	static func format_bytes(b: float) -> String:
		var units := ["B", "KB", "MB", "GB", "TB"]
		var i := 0
		while b >= 1024.0 and i < units.size() - 1:
			b /= 1024.0
			i += 1
		return "%.1f %s" % [b, units[i]]

	func _init(shaded: bool, cpu_w: float, ram_w: float) -> void:
		size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(1, 1, 1, 0.035 if shaded else 0.0)
		sb.set_corner_radius_all(3)
		sb.content_margin_left = 4.0
		sb.content_margin_right = 4.0
		sb.content_margin_top = 1.0
		sb.content_margin_bottom = 1.0
		add_theme_stylebox_override("panel", sb)

		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 4)
		add_child(h)

		_rank = Label.new()
		_rank.custom_minimum_size.x = 16.0
		_rank.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		_rank.add_theme_font_size_override("font_size", 10)
		_rank.add_theme_color_override("font_color", Color(1, 1, 1, 0.4))
		h.add_child(_rank)

		_name = Label.new()
		_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_name.custom_minimum_size.x = 60.0
		_name.clip_text = true
		_name.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		_name.mouse_filter = Control.MOUSE_FILTER_PASS
		_name.add_theme_font_size_override("font_size", 12)
		h.add_child(_name)

		_cpu_cell = BarCell.new(cpu_w)
		h.add_child(_cpu_cell)

		_ram_cell = BarCell.new(ram_w)
		h.add_child(_ram_cell)

	func set_proc(rank: int, p: Dictionary, cpu_max: float, ram_max: float, sort_metric: String) -> void:
		_rank.text = str(rank)
		_name.text = str(p.get("name", "?"))
		_name.tooltip_text = _name.text

		var cpu: float = float(p.get("cpu_percent", 0.0))
		var ram: float = float(p.get("ram_bytes", 0.0))
		_cpu_cell.set_cell(cpu / maxf(cpu_max, 1.0), "%.1f%%" % cpu, UsageGraph.CPU_COLOR, sort_metric == "cpu")
		_ram_cell.set_cell(ram / maxf(ram_max, 1.0), format_bytes(ram), UsageGraph.RAM_COLOR, sort_metric == "ram")


func _panel_title() -> String:
	return "Resource Usage"


func _left_separation() -> int:
	return 2


func _set_mode_pill(text: String, color: Color, clickable: bool, show_pill: bool) -> void:
	if _mode_pill == null or _mode_lbl == null:
		return
	_mode_pill.visible = show_pill and not text.is_empty()
	_mode_lbl.text = text
	_mode_pill.tooltip_text = "Return to live" if clickable else ""
	_mode_pill.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if clickable else Control.CURSOR_ARROW
	if show_pill:
		_mode_lbl.add_theme_color_override("font_color", color)
		_mode_pill.add_theme_stylebox_override("panel", pill_style(color))
	else:
		_mode_lbl.remove_theme_color_override("font_color")
		_mode_pill.remove_theme_stylebox_override("panel")


func _apply_error_state(message: String) -> void:
	_pinned_t = -1.0
	if _cpu_chip != null:
		_cpu_chip.set_text("CPU --")
	if _ram_chip != null:
		_ram_chip.set_text("RAM --")
	_set_mode_pill("Error", UsageGraph.BAD_COLOR, false, true)
	if _empty_lbl != null:
		_empty_lbl.text = message
	_show_procs([])
	if _graph != null:
		_graph.set_selected(-1)
		_graph.set_markers([])


func _is_sampler_error(tool_ref: tool_main) -> bool:
	if tool_ref == null or not is_instance_valid(tool_ref):
		return false
	var status: Dictionary = tool_ref.getMetricStatus()
	return str(status.get("state", "")) == "error"


func _build_panel_ui(_hrow: HBoxContainer, left: VBoxContainer, graph: UsageGraph) -> void:
	_rows.clear()

	_mode_pill = PanelContainer.new()
	_mode_pill.mouse_filter = Control.MOUSE_FILTER_STOP
	_mode_pill.visible = false
	if not _mode_pill.gui_input.is_connected(_on_mode_pill_gui_input):
		_mode_pill.gui_input.connect(_on_mode_pill_gui_input)

	_mode_lbl = Label.new()
	_mode_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_mode_lbl.add_theme_font_size_override("font_size", 11)
	_mode_pill.add_child(_mode_lbl)
	add_header_left(_mode_pill)

	_cpu_chip = Chip.new(UsageGraph.CPU_COLOR, "CPU --")
	add_header_right(_cpu_chip)

	_ram_chip = Chip.new(UsageGraph.RAM_COLOR, "RAM --")
	add_header_right(_ram_chip)

	left.add_child(_build_column_header())

	_scroll = ScrollContainer.new()
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	left.add_child(_scroll)

	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 1)
	_scroll.add_child(list)

	_empty_lbl = Label.new()
	_empty_lbl.text = "Collecting data..."
	_empty_lbl.add_theme_color_override("font_color", Color(1, 1, 1, 0.5))
	list.add_child(_empty_lbl)

	for i in MAX_TOP_PROCS:
		var row := ProcRow.new(i % 2 == 1, CPU_CELL_W, RAM_CELL_W)
		row.visible = false
		list.add_child(row)
		_rows.append(row)

	var vbar := _scroll.get_v_scroll_bar()
	if _sb_spacer != null and vbar != null:
		_sb_spacer.custom_minimum_size.x = vbar.get_combined_minimum_size().x
		_sb_spacer.visible = vbar.visible
		var sync_spacer := func() -> void:
			if is_instance_valid(_sb_spacer) and is_instance_valid(vbar):
				_sb_spacer.visible = vbar.visible
		if not vbar.visibility_changed.is_connected(sync_spacer):
			vbar.visibility_changed.connect(sync_spacer)

	if graph != null:
		graph.set_selectable(true)
		if not graph.clicked.is_connected(_on_graph_clicked):
			graph.clicked.connect(_on_graph_clicked)

	_style_sort_buttons()


func _on_tools_missing() -> void:
	_pinned_t = -1.0
	_cpu_chip.set_text("CPU --")
	_ram_chip.set_text("RAM --")
	_set_mode_pill("Unavailable", UsageGraph.WARN_COLOR, false, true)
	_empty_lbl.text = "Metrics tools not found."
	_show_procs([])


func _on_error(err: Error) -> void:
	_apply_error_state("Metrics unavailable (code %d)" % err)


func _build_column_header() -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)

	var pad := Control.new()
	pad.custom_minimum_size.x = 24.0
	row.add_child(pad)

	var lead := Label.new()
	lead.text = "Process"
	lead.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lead.add_theme_font_size_override("font_size", 11)
	lead.add_theme_color_override("font_color", Color(1, 1, 1, 0.5))
	row.add_child(lead)

	_sort_btns["cpu"] = _make_sort_button("CPU", "cpu", CPU_CELL_W)
	_sort_btns["ram"] = _make_sort_button("RAM", "ram", RAM_CELL_W)
	row.add_child(_sort_btns["cpu"])
	row.add_child(_sort_btns["ram"])

	_sb_spacer = Control.new()
	row.add_child(_sb_spacer)
	return row


func _make_sort_button(text: String, key: String, w: float) -> Button:
	var b := Button.new()
	b.text = text
	b.flat = true
	b.focus_mode = Control.FOCUS_NONE
	b.alignment = HORIZONTAL_ALIGNMENT_RIGHT
	b.custom_minimum_size = Vector2(w, 0)
	b.tooltip_text = "Sort by %s" % text
	b.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	b.add_theme_font_size_override("font_size", 12)
	b.pressed.connect(_on_sort_pressed.bind(key))
	return b


func _style_sort_buttons() -> void:
	for key in _sort_btns:
		var b: Button = _sort_btns[key]
		var col: Color = UsageGraph.CPU_COLOR if key == "cpu" else UsageGraph.RAM_COLOR
		var active: bool = (key == _sort_metric)
		var txt_col := col if active else Color(1, 1, 1, 0.6)

		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0, 0, 0, 0)
		sb.border_width_bottom = 2
		sb.border_color = col if active else Color(0, 0, 0, 0)
		sb.content_margin_left = 4.0
		sb.content_margin_right = 5.0
		sb.content_margin_top = 0.0
		sb.content_margin_bottom = 1.0

		var sb_hover: StyleBoxFlat = sb.duplicate()
		sb_hover.bg_color = Color(1, 1, 1, 0.08)

		b.add_theme_stylebox_override("normal", sb)
		b.add_theme_stylebox_override("hover", sb_hover)
		b.add_theme_stylebox_override("pressed", sb_hover)
		b.add_theme_stylebox_override("focus", sb)
		for c in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
			b.add_theme_color_override(c, txt_col)


func _on_sort_pressed(key: String) -> void:
	_sort_metric = key
	_style_sort_buttons()
	if not _is_tool_main_ready() or _is_sampler_error(ToolMain):
		return
	_update_view(ToolMain.getLongMetricSamples())


func _on_graph_clicked(i: int) -> void:
	if not _is_tool_main_ready() or _is_sampler_error(ToolMain):
		return
	var samples := ToolMain.getLongMetricSamples()
	if i < 0 or i >= samples.size():
		return
	_pinned_t = float(samples[i]["t"])
	_update_view(samples)


func _on_mode_pill_gui_input(event: InputEvent) -> void:
	if _pinned_t < 0.0:
		return
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		_on_live_pressed()


func _on_live_pressed() -> void:
	_pinned_t = -1.0
	if not _is_tool_main_ready() or _is_sampler_error(ToolMain):
		return
	_update_view(ToolMain.getLongMetricSamples())


func _on_status_changed(tool_ref: tool_main) -> void:
	if not _is_tool_main_ready():
		_on_tools_missing()
		return
	if _is_sampler_error(tool_ref):
		_apply_error_state("Performance sampler stopped due to errors")
		return
	_update_view(tool_ref.getLongMetricSamples())


func _on_refresh(tool_ref: tool_main) -> void:
	if not _is_tool_main_ready():
		_on_tools_missing()
		return

	if _is_sampler_error(tool_ref):
		_apply_error_state("Performance sampler stopped due to errors")
		return

	_empty_lbl.text = "Collecting data..."
	var samples := tool_ref.getLongMetricSamples()
	if _graph != null:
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


func _view_index(samples: Array) -> int:
	if samples.is_empty():
		return -1
	if _pinned_t >= 0.0:
		for i in range(samples.size() - 1, -1, -1):
			if float(samples[i]["t"]) == _pinned_t:
				return i
		_pinned_t = -1.0
	return samples.size() - 1


func _update_view(samples: Array) -> void:
	var idx := _view_index(samples)
	var pinned := _pinned_t >= 0.0
	if _graph != null:
		_graph.set_selected(idx if pinned else -1)

	if idx < 0:
		_cpu_chip.set_text("CPU --")
		_ram_chip.set_text("RAM --")
		_set_mode_pill("", Color.WHITE, false, false)
		_show_procs([])
		return

	var s: Dictionary = samples[idx]
	var clock := UsageGraph.format_clock(float(s["t"]))
	_cpu_chip.set_text("CPU %.0f%%" % float(s["cpu"]))
	_ram_chip.set_text("RAM %.0f%%" % float(s["ram"]))

	var mode_col := UsageGraph.WARN_COLOR if pinned else UsageGraph.GOOD_COLOR
	var mode_text := ("Snapshot  %s  ×" % clock) if pinned else "LIVE"
	_set_mode_pill(mode_text, mode_col, pinned, true)

	_show_procs(s.get("top_cpu" if _sort_metric == "cpu" else "top_ram", []))


func _show_procs(procs: Array) -> void:
	var limit := mini(MAX_TOP_PROCS, procs.size())
	var cpu_max := 0.0
	var ram_max := 0.0
	for i in limit:
		var p: Dictionary = procs[i]
		cpu_max = maxf(cpu_max, float(p.get("cpu_percent", 0.0)))
		ram_max = maxf(ram_max, float(p.get("ram_bytes", 0.0)))

	_empty_lbl.visible = (limit == 0)
	for i in _rows.size():
		var row := _rows[i]
		row.visible = i < limit
		if i < limit:
			row.set_proc(i + 1, procs[i], cpu_max, ram_max, _sort_metric)
