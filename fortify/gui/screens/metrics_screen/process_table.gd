@tool
extends VBoxContainer
class_name ProcessTable
## Sortable process list with inline CPU and RAM usage bars.
##
## Displays ranked process entries with proportional bar cells, sortable
## column headers, empty-state messaging, and editor preview data in `@tool`
## mode while emitting `sort_changed(metric)` when the active sort changes.

signal sort_changed(metric: String)

const DEFAULT_MAX_ROWS := 10
const DEFAULT_CPU_W := 72.0
const DEFAULT_RAM_W := 82.0

var max_rows: int = DEFAULT_MAX_ROWS:
	set(value):
		max_rows = maxi(0, value)
		_rebuild_rows()
		if Engine.is_editor_hint():
			_populate_editor_preview()

var cpu_cell_width: float = DEFAULT_CPU_W:
	set(value):
		cpu_cell_width = maxf(24.0, value)
		_sync_header_widths()
		_rebuild_rows()
		if Engine.is_editor_hint():
			_populate_editor_preview()

var ram_cell_width: float = DEFAULT_RAM_W:
	set(value):
		ram_cell_width = maxf(24.0, value)
		_sync_header_widths()
		_rebuild_rows()
		if Engine.is_editor_hint():
			_populate_editor_preview()

var sort_metric: String = "cpu":
	set(value):
		if value != "cpu" and value != "ram":
			return
		if sort_metric == value:
			return
		sort_metric = value
		_style_sort_buttons()
		if Engine.is_editor_hint():
			_populate_editor_preview()
		sort_changed.emit(sort_metric)

var _scroll: ScrollContainer
var _list: VBoxContainer
var _sb_spacer: Control
var _empty_lbl: Label
var _sort_btns := {}
var _rows: Array[ProcRow] = []
var _built := false
var _has_runtime_data := false


class BarCell extends Control:
	## Proportional usage bar cell with right-aligned metric text.
	##
	## Draws a rounded background track, a scaled fill bar when width is at
	## least `MIN_BAR_W`, and right-aligned text in `@tool` and runtime modes.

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

	## Updates bar fraction, label text, accent color, and emphasis state.
	##
	## Clamps `frac` to `[0.0, 1.0]` and queues a redraw.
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
		if font == null:
			return
		var base_y := (size.y + font.get_ascent(FONT_SIZE) - font.get_descent(FONT_SIZE)) * 0.5
		var col := Color(1, 1, 1, 0.95 if _strong else 0.7)
		draw_string(font, Vector2(0, base_y), _text, HORIZONTAL_ALIGNMENT_RIGHT,
				size.x - TEXT_PAD_R, FONT_SIZE, col)


class ProcRow extends PanelContainer:
	## Single process row displaying rank, process name, and CPU/RAM bar cells.
	##
	## Formats byte counts into binary IEC units (`B` through `TB`) and scales
	## each row's bar relative to the current list's maximum CPU and RAM values.

	var _rank: Label
	var _name: Label
	var _cpu_cell: BarCell
	var _ram_cell: BarCell

	## Formats `b` bytes into a human-readable string using 1024-based units.
	##
	## Scales `b` across `"B"`, `"KB"`, `"MB"`, `"GB"`, and `"TB"` up to the
	## last unit and returns a `"%.1f <unit>"` string.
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
		add_theme_stylebox_override(&"panel", sb)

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

	## Populates row rank, name, tooltip, and normalized CPU/RAM bar cells.
	##
	## Divides `cpu_percent` by `maxf(cpu_max, 1.0)` and `ram_bytes` by
	## `maxf(ram_max, 1.0)`, highlighting the cell matching `active_sort`.
	func set_proc(rank: int, p: Dictionary, cpu_max: float, ram_max: float, active_sort: String) -> void:
		_rank.text = str(rank)
		_name.text = str(p.get("name", "?"))
		_name.tooltip_text = _name.text

		var cpu: float = float(p.get("cpu_percent", 0.0))
		var ram: float = float(p.get("ram_bytes", 0.0))
		_cpu_cell.set_cell(cpu / maxf(cpu_max, 1.0), "%.1f%%" % cpu, UsageGraph.CPU_COLOR, active_sort == "cpu")
		_ram_cell.set_cell(ram / maxf(ram_max, 1.0), format_bytes(ram), UsageGraph.RAM_COLOR, active_sort == "ram")


func _init() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_theme_constant_override("separation", 2)


func _ready() -> void:
	_build_once()
	if Engine.is_editor_hint() and not _has_runtime_data:
		_populate_editor_preview()


func _build_once() -> void:
	if _built and is_instance_valid(_list):
		return
	_built = true

	add_child(_build_column_header())

	_scroll = ScrollContainer.new()
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(_scroll)

	_list = VBoxContainer.new()
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", 1)
	_scroll.add_child(_list)

	_empty_lbl = Label.new()
	_empty_lbl.text = "Collecting data..."
	_empty_lbl.add_theme_color_override("font_color", Color(1, 1, 1, 0.5))
	_list.add_child(_empty_lbl)

	_rebuild_rows()

	var vbar := _scroll.get_v_scroll_bar()
	if _sb_spacer != null and vbar != null:
		_sb_spacer.custom_minimum_size.x = vbar.get_combined_minimum_size().x
		_sb_spacer.visible = vbar.visible
		var sync_spacer := func() -> void:
			if is_instance_valid(_sb_spacer) and is_instance_valid(vbar):
				_sb_spacer.visible = vbar.visible
		if not vbar.visibility_changed.is_connected(sync_spacer):
			vbar.visibility_changed.connect(sync_spacer)

	_style_sort_buttons()


func _sync_header_widths() -> void:
	if _sort_btns.has("cpu") and is_instance_valid(_sort_btns["cpu"]):
		_sort_btns["cpu"].custom_minimum_size.x = cpu_cell_width
	if _sort_btns.has("ram") and is_instance_valid(_sort_btns["ram"]):
		_sort_btns["ram"].custom_minimum_size.x = ram_cell_width


func _rebuild_rows() -> void:
	if not _built or not is_instance_valid(_list):
		return

	for row in _rows:
		if is_instance_valid(row):
			row.queue_free()
	_rows.clear()

	for i in max_rows:
		var row := ProcRow.new(i % 2 == 1, cpu_cell_width, ram_cell_width)
		row.visible = false
		_list.add_child(row)
		_rows.append(row)


func _populate_editor_preview() -> void:
	if not Engine.is_editor_hint() or _has_runtime_data or max_rows <= 0:
		return
	var sample_procs: Array[Dictionary] = [
		{"name": "godot.editor (preview)", "cpu_percent": 18.4, "ram_bytes": 640.0 * 1024.0 * 1024.0},
		{"name": "language_server (preview)", "cpu_percent": 6.2, "ram_bytes": 290.0 * 1024.0 * 1024.0},
		{"name": "compositor (preview)", "cpu_percent": 2.5, "ram_bytes": 145.0 * 1024.0 * 1024.0},
	]
	if sort_metric == "ram":
		sample_procs.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			return float(a["ram_bytes"]) > float(b["ram_bytes"]))
	else:
		sample_procs.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			return float(a["cpu_percent"]) > float(b["cpu_percent"]))
	_apply_processes(sample_procs)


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

	_sort_btns["cpu"] = _make_sort_button("CPU", "cpu", cpu_cell_width)
	_sort_btns["ram"] = _make_sort_button("RAM", "ram", ram_cell_width)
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
		if not is_instance_valid(b):
			continue
		var col: Color = UsageGraph.CPU_COLOR if key == "cpu" else UsageGraph.RAM_COLOR
		var active: bool = (key == sort_metric)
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

		b.add_theme_stylebox_override(&"normal", sb)
		b.add_theme_stylebox_override(&"hover", sb_hover)
		b.add_theme_stylebox_override(&"pressed", sb_hover)
		b.add_theme_stylebox_override(&"focus", sb)
		for c in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
			b.add_theme_color_override(c, txt_col)


func _on_sort_pressed(key: String) -> void:
	sort_metric = key


## Sets the empty-state label text shown when no process rows are displayed.
##
## Ensures the UI is built first and updates `_empty_lbl.text` if valid.
func set_empty_message(message: String) -> void:
	_build_once()
	if is_instance_valid(_empty_lbl):
		_empty_lbl.text = message


## Displays up to `max_rows` process entries and marks runtime data as active.
##
## Ensures the UI is built first, sets `_has_runtime_data` outside editor
## mode, and updates visible rows and normalization bounds via `_apply_processes`.
func set_processes(procs: Array) -> void:
	_build_once()
	if not Engine.is_editor_hint():
		_has_runtime_data = true
	_apply_processes(procs)


func _apply_processes(procs: Array) -> void:
	var limit := mini(max_rows, procs.size())
	var cpu_max := 0.0
	var ram_max := 0.0
	for i in limit:
		var p: Dictionary = procs[i]
		cpu_max = maxf(cpu_max, float(p.get("cpu_percent", 0.0)))
		ram_max = maxf(ram_max, float(p.get("ram_bytes", 0.0)))

	if is_instance_valid(_empty_lbl):
		_empty_lbl.visible = (limit == 0)

	for i in _rows.size():
		var row := _rows[i]
		if is_instance_valid(row):
			row.visible = i < limit
			if i < limit:
				row.set_proc(i + 1, procs[i], cpu_max, ram_max, sort_metric)
