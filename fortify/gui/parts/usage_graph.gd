@tool
extends Control
class_name UsageGraph
## Dual-series time-series line graph for CPU and RAM usage with markers and hover/selection.
##
## Plots up to two percentage series (`CPU` and `RAM`) over time in `@tool`
## and runtime modes, rendering horizontal/vertical gridlines, reference
## markers, selection highlights, interactive hover callouts, and optional
## click selection while emitting `hovered` and `clicked`.

signal hovered(index: int)
signal clicked(index: int)

enum MarkerStyle { LABEL_ONLY, DASHED, DOTTED }

const CPU_COLOR := Color(0.0, 0.809, 0.317, 1.0)
const RAM_COLOR := Color(0.0, 0.829, 0.938, 1.0)
const GOOD_COLOR := Color(0.35, 0.90, 0.45)
const BAD_COLOR := Color(1.00, 0.35, 0.35)
const WARN_COLOR := Color(0.95, 0.78, 0.25)
const FONT_SIZE := 10
# Minimum vertical spacing in pixels between adjusted marker labels.
const LABEL_MIN_GAP := 12.0

# Maximum sample points supported by the graph; not enforced inside this class.
@export var max_points := 60
@export var y_max := 100.0
@export var left_margin := 32.0
@export var top_margin := 6.0
@export var right_margin := 8.0
@export var bottom_margin := 6.0
@export var selectable := false:
	set(v):
		selectable = v
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if selectable else Control.CURSOR_ARROW

var _times := PackedFloat64Array()
var _cpu := PackedFloat32Array()
var _ram := PackedFloat32Array()
var _cpu_col := CPU_COLOR
var _ram_col := RAM_COLOR
var _hover := -1
var _selected := -1
var _markers: Array = []


static func _local_offset_seconds() -> int:
	return int(Time.get_time_zone_from_system().get("bias", 0)) * 60


## Converts a Unix timestamp in seconds to a local `"HH:MM:SS"` clock string.
##
## Applies the system timezone bias from `_local_offset_seconds()` before
## formatting hours, minutes, and seconds with leading zeros.
static func format_clock(unix_sec: float) -> String:
	var local_unix := int(unix_sec) + _local_offset_seconds()
	var d := Time.get_datetime_dict_from_unix_time(local_unix)
	return "%02d:%02d:%02d" % [d["hour"], d["minute"], d["second"]]


func _init() -> void:
	custom_minimum_size = Vector2(200, 80)
	size_flags_horizontal = Control.SIZE_EXPAND_FILL


func _ready() -> void:
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if selectable else Control.CURSOR_ARROW
	if Engine.is_editor_hint() and _cpu.is_empty():
		_seed_editor_preview()


func _seed_editor_preview() -> void:
	var count := 24
	var now := Time.get_unix_time_from_system()
	var times := PackedFloat64Array()
	var cpu := PackedFloat32Array()
	var ram := PackedFloat32Array()
	times.resize(count)
	cpu.resize(count)
	ram.resize(count)

	for i in count:
		var t := float(i) / float(count - 1)
		times[i] = now - float(count - 1 - i)
		cpu[i] = clampf(35.0 + 25.0 * sin(t * TAU * 1.5) + 12.0 * cos(t * TAU * 3.0), 5.0, 95.0)
		ram[i] = clampf(52.0 + 10.0 * cos(t * TAU * 0.75) + 4.0 * sin(t * TAU * 2.0), 10.0, 95.0)

	set_data(times, cpu, ram)
	set_markers([{"value": 80.0, "color": WARN_COLOR, "text": "80%", "style": MarkerStyle.DASHED}])


func set_selectable(enabled: bool) -> void:
	selectable = enabled


## Sets values and color for series `0` (CPU) or `1` (RAM) and redraws.
##
## Logs a warning and leaves state unchanged if `index` is anything other than
## `0` or `1`; clamps `_hover` and `_selected` to the new `_cpu` length before
## queuing a redraw.
func set_series(index: int, values: PackedFloat32Array, color: Color) -> void:
	if index == 0:
		_cpu = values
		_cpu_col = color
	elif index == 1:
		_ram = values
		_ram_col = color
	else:
		push_warning("UsageGraph supports two series (0 = CPU, 1 = RAM)")
		return
	_clamp_and_redraw()


func set_data(times: PackedFloat64Array, cpu: PackedFloat32Array, ram: PackedFloat32Array) -> void:
	_times = times
	_cpu = cpu
	_ram = ram
	_clamp_and_redraw()


## Populates timestamps and CPU/RAM series from an array of sample dictionaries.
##
## Reads `"t"` (required), `"cpu"` (defaults to `0.0`), and `"ram"` (defaults
## to `0.0`) from each dictionary in `samples`, then delegates to `set_data`.
func set_samples(samples: Array) -> void:
	var n := samples.size()
	var times := PackedFloat64Array()
	var cpu := PackedFloat32Array()
	var ram := PackedFloat32Array()
	times.resize(n)
	cpu.resize(n)
	ram.resize(n)

	for i in n:
		var s: Dictionary = samples[i]
		times[i] = float(s["t"])
		cpu[i] = float(s.get("cpu", 0.0))
		ram[i] = float(s.get("ram", 0.0))

	set_data(times, cpu, ram)


func set_markers(markers: Array) -> void:
	_markers = markers
	queue_redraw()


func set_selected(index: int) -> void:
	if index != _selected:
		_selected = index
		queue_redraw()


func _clamp_and_redraw() -> void:
	if _hover >= _cpu.size():
		_hover = -1
	if _selected >= _cpu.size():
		_selected = -1
	queue_redraw()


func _plot_rect() -> Rect2:
	return Rect2(
		left_margin,
		top_margin,
		maxf(1.0, size.x - left_margin - right_margin),
		maxf(1.0, size.y - top_margin - bottom_margin)
	)


func _x_at(i: int, r: Rect2) -> float:
	return r.position.x + r.size.x * float(i) / float(maxi(1, _cpu.size() - 1))


func _y_at(v: float, r: Rect2) -> float:
	return r.position.y + r.size.y * (1.0 - clampf(v / y_max, 0.0, 1.0))


func _draw() -> void:
	var font := get_theme_default_font()
	var dim := Color(1, 1, 1, 0.55)
	var grid_col := Color(1, 1, 1, 0.1)
	var r := _plot_rect()

	for pct in [0, 25, 50, 75, 100]:
		var gy := _y_at(y_max * pct / 100.0, r)
		draw_line(Vector2(r.position.x, gy), Vector2(r.end.x, gy), grid_col, 1.0)
		if pct % 50 == 0:
			draw_string(font, Vector2(0.0, gy + 4.0), "%d%%" % pct, HORIZONTAL_ALIGNMENT_RIGHT, left_margin - 6.0, FONT_SIZE, dim)

	var n := _cpu.size()
	if n < 2:
		draw_string(font, Vector2(r.position.x, r.position.y + r.size.y * 0.5 + 4.0), "Collecting data...",
				HORIZONTAL_ALIGNMENT_CENTER, r.size.x, 12, dim)
		return

	_draw_quarters_and_bounds(font, r, dim, grid_col)
	_draw_marker_lines(r)
	_draw_series(_ram, _ram_col, r)
	_draw_series(_cpu, _cpu_col, r)
	_draw_marker_labels(font, r)
	_draw_selected(r)

	if _hover >= 0 and _hover < mini(n, _ram.size()):
		_draw_hover(font, r)


func _draw_quarters_and_bounds(font: Font, r: Rect2, col: Color, grid_col: Color) -> void:
	var show_times := bottom_margin >= 16.0 and _times.size() == _cpu.size()
	for q in range(5):
		var frac := float(q) * 0.25
		var gx := r.position.x + r.size.x * frac
		var tick_end := r.end.y + (3.0 if show_times and (q == 0 or q == 4) else 0.0)
		draw_line(Vector2(gx, r.position.y), Vector2(gx, tick_end), grid_col, 1.0)

	if not show_times:
		return

	var start_txt := format_clock(_times[0])
	var start_x := clampf(r.position.x - 4.0, 0.0, maxf(0.0, size.x - 1.0))
	draw_string(font, Vector2(start_x, r.end.y + 15.0), start_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE, col)

	var end_txt := format_clock(_times[_cpu.size() - 1])
	var end_w := font.get_string_size(end_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE).x
	var end_x := clampf(r.end.x - end_w + 4.0, 0.0, maxf(0.0, size.x - end_w))
	draw_string(font, Vector2(end_x, r.end.y + 15.0), end_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE, col)


func _draw_marker_lines(r: Rect2) -> void:
	for m in _markers:
		var style: int = int(m.get("style", MarkerStyle.LABEL_ONLY))
		if style == MarkerStyle.LABEL_ONLY:
			continue
		var y := _y_at(float(m["value"]), r)
		var c: Color = m["color"]
		var is_dotted := style == MarkerStyle.DOTTED
		draw_dashed_line(
			Vector2(r.position.x, y),
			Vector2(r.end.x, y),
			Color(c, 0.9),
			1.5 if is_dotted else 1.0,
			2.0 if is_dotted else 6.0
		)


func _draw_marker_labels(font: Font, r: Rect2) -> void:
	if right_margin <= 8.0 or _markers.is_empty():
		return

	var items: Array = []
	for m in _markers:
		var txt: String = str(m.get("text", ""))
		if not txt.is_empty():
			items.append({"y": _y_at(float(m["value"]), r), "text": txt, "color": m["color"]})
	if items.is_empty():
		return

	items.sort_custom(func(a, b): return a["y"] < b["y"])
	for i in range(1, items.size()):
		items[i]["y"] = maxf(items[i]["y"], items[i - 1]["y"] + LABEL_MIN_GAP)
	for i in range(items.size() - 2, -1, -1):
		items[i]["y"] = minf(items[i]["y"], items[i + 1]["y"] - LABEL_MIN_GAP)

	for it in items:
		draw_string(font, Vector2(r.end.x + 5.0, float(it["y"]) + 4.0), it["text"],
				HORIZONTAL_ALIGNMENT_LEFT, right_margin - 6.0, FONT_SIZE, it["color"])


func _draw_selected(r: Rect2) -> void:
	if _selected < 0 or _selected >= mini(_cpu.size(), _ram.size()):
		return
	var sx := _x_at(_selected, r)
	draw_line(Vector2(sx, r.position.y), Vector2(sx, r.end.y), Color(1, 1, 1, 0.85), 1.5)
	for pair in [[_y_at(_cpu[_selected], r), _cpu_col], [_y_at(_ram[_selected], r), _ram_col]]:
		var p := Vector2(sx, pair[0])
		draw_circle(p, 5.0, Color(1, 1, 1, 0.9))
		draw_circle(p, 3.5, pair[1])


func _draw_series(vals: PackedFloat32Array, col: Color, r: Rect2) -> void:
	var pts := PackedVector2Array()
	pts.resize(vals.size())
	for i in vals.size():
		pts[i] = Vector2(_x_at(i, r), _y_at(vals[i], r))
	draw_polyline(pts, col, 2.0, true)


func _draw_box(font: Font, rect: Rect2, txt: String, col: Color, border_col: Color, fs: int) -> void:
	draw_rect(rect, Color(0.07, 0.08, 0.10, 0.94))
	draw_rect(rect, border_col, false, 1.0)
	draw_string(font, Vector2(rect.position.x + 4.0, rect.position.y + 2.0 + font.get_ascent(fs)),
			txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)


func _draw_hover(font: Font, r: Rect2) -> void:
	var x := _x_at(_hover, r)
	draw_line(Vector2(x, r.position.y), Vector2(x, r.end.y), Color(1, 1, 1, 0.25), 1.0)

	var items: Array = [
		{"v": _cpu[_hover], "c": _cpu_col},
		{"v": _ram[_hover], "c": _ram_col},
	]
	items.sort_custom(func(a, b): return a["v"] > b["v"])

	var fs := FONT_SIZE + 1
	for k in items.size():
		var v: float = items[k]["v"]
		var c: Color = items[k]["c"]
		var p := Vector2(x, _y_at(v, r))
		var txt := "%.1f%%" % v
		var ts := font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs)
		var box := Vector2(ts.x + 8.0, ts.y + 4.0)
		var bx := x + 8.0 if x + 8.0 + box.x <= r.end.x else x - 8.0 - box.x
		var by := clampf((p.y - box.y - 5.0) if k == 0 else (p.y + 5.0), 0.0, maxf(0.0, r.end.y - box.y))
		draw_circle(p, 3.5, c)
		_draw_box(font, Rect2(bx, by, box.x, box.y), txt, c, Color(c, 0.8), fs)

	if _hover < _times.size():
		var t_txt := format_clock(_times[_hover])
		var t_size := font.get_string_size(t_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE)
		var t_box := Vector2(t_size.x + 8.0, t_size.y + 4.0)
		var tx := clampf(x - t_box.x * 0.5, 0.0, maxf(0.0, size.x - t_box.x))
		var ty := r.end.y + 3.0
		_draw_box(font, Rect2(tx, ty, t_box.x, t_box.y), t_txt, Color(1, 1, 1, 0.85), Color(1, 1, 1, 0.35), FONT_SIZE)


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		_set_hover(_index_at(event.position.x))
	elif selectable and event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		var i := _index_at(event.position.x)
		if i >= 0:
			clicked.emit(i)


func _notification(what: int) -> void:
	if what == NOTIFICATION_MOUSE_EXIT:
		_set_hover(-1)
	elif what == NOTIFICATION_RESIZED or what == NOTIFICATION_THEME_CHANGED:
		queue_redraw()


func _index_at(x: float) -> int:
	var n := _cpu.size()
	if n < 2:
		return -1
	var r := _plot_rect()
	if x < r.position.x - 4.0 or x > r.end.x + 4.0:
		return -1
	return clampi(roundi((x - r.position.x) / r.size.x * float(n - 1)), 0, n - 1)


func _set_hover(i: int) -> void:
	if i != _hover:
		_hover = i
		queue_redraw()
		hovered.emit(i)
