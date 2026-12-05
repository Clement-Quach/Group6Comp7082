@tool
class_name DataTable
extends VBoxContainer
## Paginated table control built on `Tree` with batch/row actions and dialogs.
##
## Renders configurable columns, front-clipped text cells, custom centered
## action buttons, column divider lines, batch triggers, page-size controls,
## and confirmation/overwrite/notice dialogs in `@tool` and runtime contexts.

signal action_requested(action_id: String, row_keys: Array)
signal overwrite_requested(row_keys: Array)
signal page_or_size_changed()

@export var page_size_options: PackedInt32Array = PackedInt32Array([10, 25, 50, 100]):
	set(value):
		page_size_options = value if not value.is_empty() else PackedInt32Array([25])
		_rebuild_page_size_selector()

@export var column_divider_color: Color = Color(1.0, 1.0, 1.0, 0.16):
	set(value):
		column_divider_color = value
		if _divider_overlay != null:
			_divider_overlay.queue_redraw()

@export var divider_x_offset: float = 0.0:
	set(value):
		divider_x_offset = value
		if _divider_overlay != null:
			_divider_overlay.queue_redraw()
		_tree.queue_redraw() if _tree != null else null

var _columns: Array[Dictionary] = []
var _rows: Array[Dictionary] = []
var _actions: Array[Dictionary] = []
var _show_batch_bar: bool = true
var _actions_col_index: int = -1
var _front_clip_col_index: int = -1

var _current_page: int = 0
var _page_size: int = 25

var _top_bar: HBoxContainer
var _batch_buttons: Array[Button] = []
var _tree: Tree
var _divider_overlay: Control

var _action_hitboxes: Dictionary = {}
var _hovered_action_item: TreeItem = null
var _hovered_action_id: String = ""

var _btn_prev_page: Button
var _btn_next_page: Button
var _lbl_page: Label
var _opt_page_size: OptionButton
var _lbl_total: Label

var _confirm_dialog: ConfirmationDialog
var _overwrite_dialog: ConfirmationDialog
var _info_dialog: AcceptDialog

var _pending_action_id: String = ""
var _pending_action_keys: Array = []
var _pending_overwrite_keys: Array = []
var _action_icons: Dictionary = {}


func _ready() -> void:
	_build_ui()
	_build_dialogs()
	_render_all()
	resized.connect(_on_table_resized)


## Replaces column definitions, rows, and actions, then rebuilds the table UI.
##
## Builds or reuses custom action icons, resets `_current_page` to `0` when
## `reset_page` is true, clamps the page index, renders the table, and defers
## a layout metric refresh.
func set_table_data(
	columns: Array[Dictionary],
	rows: Array[Dictionary],
	actions: Array[Dictionary] = [],
	show_batch_bar: bool = true,
	reset_page: bool = false
) -> void:
	_columns = columns
	_rows = rows
	_actions = actions
	_show_batch_bar = show_batch_bar

	_action_icons.clear()
	for act in _actions:
		var aid := str(act.get("id", ""))
		if not aid.is_empty():
			var custom_icon: Variant = act.get("icon", null)
			if custom_icon is Texture2D and custom_icon != null:
				_action_icons[aid] = custom_icon
			else:
				var col: Color = act.get("color", Color(0.75, 0.75, 0.75))
				_action_icons[aid] = _make_icon(col)

	if reset_page:
		_current_page = 0
	_clamp_page()
	_render_all()
	call_deferred("_refresh_layout_metrics")


## Updates row data and re-renders the current or reset page without rebuilding columns.
##
## Resets `_current_page` to `0` when `reset_page` is true, clamps the page,
## redraws visible rows, and schedules a deferred layout metric refresh.
func set_rows(rows: Array[Dictionary], reset_page: bool = false) -> void:
	_rows = rows
	if reset_page:
		_current_page = 0
	_clamp_page()
	_render_page()
	call_deferred("_refresh_layout_metrics")


func get_all_keys() -> Array:
	var keys: Array = []
	for row in _rows:
		if row.has("key"):
			keys.append(row["key"])
	return keys


func trigger_action_by_id(action_id: String, keys: Array) -> void:
	_trigger_action(action_id, keys)


func set_batch_bar_visible(visible_flag: bool) -> void:
	if _top_bar != null:
		_top_bar.visible = visible_flag


## Opens the overwrite confirmation dialog with a copy of `keys` and `message`.
##
## Stores `keys` in `_pending_overwrite_keys` so approving emits
## `overwrite_requested` and canceling clears the pending list.
func prompt_overwrite(keys: Array, message: String) -> void:
	_pending_overwrite_keys = keys.duplicate()
	_overwrite_dialog.dialog_text = message
	_overwrite_dialog.popup_centered()


func show_notice(title: String, message: String) -> void:
	_info_dialog.title = title
	_info_dialog.dialog_text = message
	_info_dialog.popup_centered()


func _build_ui() -> void:
	for child in get_children():
		child.queue_free()

	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL

	_top_bar = HBoxContainer.new()
	_top_bar.add_theme_constant_override("separation", 8)
	add_child(_top_bar)

	_tree = Tree.new()
	_tree.column_titles_visible = true
	_tree.hide_root = true
	_tree.select_mode = Tree.SELECT_ROW
	_tree.scroll_horizontal_enabled = false
	_tree.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_tree.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_tree.add_theme_constant_override(&"h_separation", 8)
	_tree.gui_input.connect(_on_tree_gui_input)
	_tree.mouse_exited.connect(_on_tree_mouse_exited)
	_tree.item_collapsed.connect(func(_item: TreeItem) -> void:
		if _divider_overlay != null:
			_divider_overlay.queue_redraw()
	)
	add_child(_tree)

	_divider_overlay = Control.new()
	_divider_overlay.name = "ColumnDividersOverlay"
	_divider_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_divider_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_divider_overlay.draw.connect(_on_draw_column_dividers)
	_tree.add_child(_divider_overlay)

	var bottom_bar := HBoxContainer.new()
	bottom_bar.add_theme_constant_override("separation", 8)
	add_child(bottom_bar)

	_btn_prev_page = Button.new()
	_btn_prev_page.text = "Prev"
	_btn_prev_page.pressed.connect(_on_prev_page)
	bottom_bar.add_child(_btn_prev_page)

	_lbl_page = Label.new()
	_lbl_page.text = "Page 1 / 1"
	bottom_bar.add_child(_lbl_page)

	_btn_next_page = Button.new()
	_btn_next_page.text = "Next"
	_btn_next_page.pressed.connect(_on_next_page)
	bottom_bar.add_child(_btn_next_page)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bottom_bar.add_child(spacer)

	var lbl_per_page := Label.new()
	lbl_per_page.text = "Per page:"
	bottom_bar.add_child(lbl_per_page)

	_opt_page_size = OptionButton.new()
	_opt_page_size.item_selected.connect(_on_page_size_selected)
	bottom_bar.add_child(_opt_page_size)
	_rebuild_page_size_selector()

	var sep := VSeparator.new()
	bottom_bar.add_child(sep)

	_lbl_total = Label.new()
	_lbl_total.text = "Total items: 0"
	bottom_bar.add_child(_lbl_total)


func _build_dialogs() -> void:
	_confirm_dialog = ConfirmationDialog.new()
	_confirm_dialog.title = "Warning"
	_confirm_dialog.ok_button_text = "Approve"
	_confirm_dialog.cancel_button_text = "Cancel"
	_confirm_dialog.confirmed.connect(_on_confirm_approved)
	add_child(_confirm_dialog)

	_overwrite_dialog = ConfirmationDialog.new()
	_overwrite_dialog.title = "Overwrite Conflict"
	_overwrite_dialog.ok_button_text = "Force Overwrite"
	_overwrite_dialog.cancel_button_text = "Back Off"
	_overwrite_dialog.confirmed.connect(_on_force_overwrite_confirmed)
	_overwrite_dialog.canceled.connect(_on_backoff_canceled)
	add_child(_overwrite_dialog)

	_info_dialog = AcceptDialog.new()
	add_child(_info_dialog)


func _rebuild_batch_bar() -> void:
	if _top_bar == null:
		return
	for btn in _batch_buttons:
		btn.queue_free()
	_batch_buttons.clear()

	_top_bar.visible = _show_batch_bar and not _actions.is_empty()
	if not _top_bar.visible:
		return

	for act in _actions:
		var btn := Button.new()
		btn.text = str(act.get("batch_label", act.get("label", "Action")))
		var aid := str(act.get("id", ""))
		btn.pressed.connect(func() -> void:
			_trigger_action(aid, get_all_keys())
		)
		_top_bar.add_child(btn)
		_batch_buttons.append(btn)


func _configure_columns() -> void:
	if _tree == null:
		return
	var has_actions := not _actions.is_empty()
	var total_cols := _columns.size() + (1 if has_actions else 0)
	_tree.columns = max(total_cols, 1)
	_actions_col_index = _columns.size() if has_actions else -1
	_front_clip_col_index = -1

	for c in _columns.size():
		var col: Dictionary = _columns[c]
		_tree.set_column_title(c, str(col.get("label", "")))
		var expand := bool(col.get("expand", true))
		_tree.set_column_expand(c, expand)
		var min_w := int(col.get("min_width", 0))
		if min_w > 0:
			_tree.set_column_custom_minimum_width(c, min_w)
		if (bool(col.get("clip_front", false)) or bool(col.get("scrollable", false))) and _front_clip_col_index == -1:
			_front_clip_col_index = c

	if has_actions:
		_tree.set_column_title(_actions_col_index, "Actions")
		_tree.set_column_expand(_actions_col_index, false)
		var btn_w := 24
		var gap := 8
		var needed_w :int = _actions.size() * btn_w + max(_actions.size() - 1, 0) * gap + 24
		_tree.set_column_custom_minimum_width(_actions_col_index, max(needed_w, 120))


func _rebuild_page_size_selector() -> void:
	if _opt_page_size == null:
		return
	_opt_page_size.clear()
	var selected_idx := 0
	for i in page_size_options.size():
		var sz := int(page_size_options[i])
		if sz <= 0:
			continue
		_opt_page_size.add_item(str(sz), sz)
		if sz == _page_size:
			selected_idx = i
	if _opt_page_size.item_count > 0:
		_opt_page_size.select(selected_idx)
		_page_size = _opt_page_size.get_item_id(selected_idx)


func _clamp_page() -> void:
	var total_pages := _get_total_pages()
	_current_page = clampi(_current_page, 0, max(total_pages - 1, 0))


func _get_total_pages() -> int:
	if _rows.is_empty():
		return 1
	return ceili(float(_rows.size()) / float(max(_page_size, 1)))


func _render_all() -> void:
	_rebuild_batch_bar()
	_configure_columns()
	_render_page()


func _render_page() -> void:
	if _tree == null:
		return
	_tree.clear()
	_action_hitboxes.clear()
	_hovered_action_item = null
	_hovered_action_id = ""
	var root := _tree.create_item()

	var total_count := _rows.size()
	var total_pages := _get_total_pages()
	_clamp_page()

	var start := _current_page * _page_size
	var end :int= min(start + _page_size, total_count)

	for idx in range(start, end):
		var row: Dictionary = _rows[idx]
		var cells: Array = row.get("cells", [])
		var tooltips: Array = row.get("tooltips", [])
		var item := _tree.create_item(root)
		var row_key: Variant = row.get("key", idx)
		item.set_metadata(0, {
			"key": row_key,
			"cells": cells,
		})

		for c in _columns.size():
			var text := str(cells[c]) if c < cells.size() else ""
			if c == _front_clip_col_index:
				item.set_cell_mode(c, TreeItem.CELL_MODE_CUSTOM)
				item.set_custom_color(c, Color.WHITE)
				item.set_custom_draw(c, self, &"_draw_front_clipped_cell")
			else:
				item.set_text(c, text)

			if c < tooltips.size() and not str(tooltips[c]).is_empty():
				item.set_tooltip_text(c, str(tooltips[c]))
			elif c == _front_clip_col_index:
				item.set_tooltip_text(c, text)
			elif not bool(_columns[c].get("expand", true)):
				item.set_tooltip_text(c, text)

		if _actions_col_index >= 0:
			item.set_cell_mode(_actions_col_index, TreeItem.CELL_MODE_CUSTOM)
			item.set_custom_draw(_actions_col_index, self, &"_draw_centered_actions_cell")

	var has_rows := total_count > 0
	for btn in _batch_buttons:
		btn.disabled = not has_rows

	_lbl_page.text = "Page %d / %d" % [_current_page + 1, total_pages]
	_btn_prev_page.disabled = _current_page <= 0
	_btn_next_page.disabled = _current_page >= total_pages - 1
	_lbl_total.text = "Total items: %d" % total_count

	if _divider_overlay != null:
		_divider_overlay.queue_redraw()


func _refresh_layout_metrics() -> void:
	if _tree == null:
		return
	_tree.queue_redraw()
	if _divider_overlay != null:
		_divider_overlay.queue_redraw()


func _on_table_resized() -> void:
	_refresh_layout_metrics()


func _get_tree_font() -> Font:
	if _tree != null and _tree.has_theme_font(&"font"):
		var f := _tree.get_theme_font(&"font")
		if f != null:
			return f
	return ThemeDB.fallback_font


func _get_tree_font_size() -> int:
	if _tree != null and _tree.has_theme_font_size(&"font_size"):
		var sz := _tree.get_theme_font_size(&"font_size")
		if sz > 0:
			return sz
	return ThemeDB.fallback_font_size


func _get_tree_base_x() -> float:
	var x := -_tree.get_scroll().x + divider_x_offset
	if _tree.has_theme_stylebox(&"panel"):
		var sb := _tree.get_theme_stylebox(&"panel")
		if sb != null:
			x += sb.content_margin_left
	return x


func _get_column_x_span(col_idx: int) -> Vector2:
	var x := _get_tree_base_x()
	for c in range(col_idx):
		x += float(_tree.get_column_width(c))
	var w := float(_tree.get_column_width(col_idx))
	return Vector2(x, w)


## Truncates leading characters with a `"…"` prefix so `text` fits `avail_w`.
##
## Uses binary search over `text` suffixes to find the longest trailing slice
## that fits within `avail_w`; returns `""` if `text` is empty, `font` is null,
## `avail_w` is non-positive, or even `"…"` exceeds `avail_w`.
func _fit_front_clipped_text(text: String, avail_w: float, font: Font, font_size: int) -> String:
	if text.is_empty() or font == null or avail_w <= 0.0:
		return ""
	if font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x <= avail_w:
		return text

	var prefix := "…"
	if font.get_string_size(prefix, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x > avail_w:
		return ""

	var lo := 0
	var hi := text.length()
	var best := prefix
	while lo <= hi:
		var mid := (lo + hi) / 2
		var candidate := prefix + text.substr(mid)
		var w := font.get_string_size(candidate, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
		if w <= avail_w:
			best = candidate
			hi = mid - 1
		else:
			lo = mid + 1
	return best


func _draw_front_clipped_cell(item: TreeItem, rect: Rect2) -> void:
	var meta: Dictionary = item.get_metadata(0) if item.get_metadata(0) is Dictionary else {}
	var cells: Array = meta.get("cells", [])
	var raw_text := str(cells[_front_clip_col_index]) if _front_clip_col_index >= 0 and _front_clip_col_index < cells.size() else ""

	var font := _get_tree_font()
	var font_size := _get_tree_font_size()
	if font == null:
		return

	var pad_x := 6.0
	var avail_w :float = max(rect.size.x - pad_x * 2.0, 0.0)
	var display_text := _fit_front_clipped_text(raw_text, avail_w, font, font_size)
	var baseline_y := rect.position.y + (rect.size.y + font.get_ascent(font_size) - font.get_descent(font_size)) * 0.5

	_tree.draw_string(
		font,
		Vector2(rect.position.x + pad_x, baseline_y),
		display_text,
		HORIZONTAL_ALIGNMENT_LEFT,
		avail_w,
		font_size,
		Color.WHITE
	)


func _draw_centered_actions_cell(item: TreeItem, rect: Rect2) -> void:
	if _actions.is_empty():
		return

	var meta: Dictionary = item.get_metadata(0) if item.get_metadata(0) is Dictionary else {}
	var row_key: Variant = meta.get("key", null)

	var span := _get_column_x_span(_actions_col_index)
	var col_x := span.x if span.y > 0.0 else rect.position.x
	var col_w := span.y if span.y > 0.0 else rect.size.x

	var icon_size := 16.0
	var gap := 8.0
	var count := _actions.size()
	var total_w :float = count * icon_size + max(count - 1, 0) * gap
	var start_x := col_x + (col_w - total_w) * 0.5
	var center_y := rect.position.y + rect.size.y * 0.5

	var boxes: Array = []
	for a_idx in count:
		var act: Dictionary = _actions[a_idx]
		var aid := str(act.get("id", ""))
		var col: Color = act.get("color", Color(0.75, 0.75, 0.75))
		var icon: Texture2D = _action_icons.get(aid)
		var x := start_x + a_idx * (icon_size + gap)
		var btn_rect := Rect2(x, center_y - icon_size * 0.5, icon_size, icon_size)
		var is_hovered := (item == _hovered_action_item and aid == _hovered_action_id and not aid.is_empty())

		if is_hovered:
			var pad := 3.0
			var hover_rect := btn_rect.grow(pad)
			_tree.draw_rect(hover_rect, Color(col.r, col.g, col.b, 0.24), true)
			_tree.draw_rect(hover_rect, Color(col.r, col.g, col.b, 0.85), false, 1.0)

		if icon != null:
			var tint := col.lightened(0.25) if is_hovered else Color.WHITE
			_tree.draw_texture_rect(icon, btn_rect, false, tint)

		boxes.append({
			"rect": btn_rect,
			"action_id": aid,
			"key": row_key,
			"tooltip": str(act.get("tooltip", act.get("label", aid))),
			"color": col,
		})

	_action_hitboxes[item] = boxes


func _on_tree_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and _actions_col_index >= 0:
		var mm := event as InputEventMouseMotion
		var item := _tree.get_item_at_position(mm.position)
		var tip := ""
		var next_item: TreeItem = null
		var next_aid := ""

		if item != null and _action_hitboxes.has(item):
			for box in _action_hitboxes[item]:
				var hit_rect := (box["rect"] as Rect2).grow(3.0)
				if hit_rect.has_point(mm.position):
					tip = str(box.get("tooltip", ""))
					next_item = item
					next_aid = str(box.get("action_id", ""))
					break

		_tree.tooltip_text = tip
		if next_item != _hovered_action_item or next_aid != _hovered_action_id:
			_hovered_action_item = next_item
			_hovered_action_id = next_aid
			_tree.queue_redraw()
		return

	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed and _actions_col_index >= 0:
			var item := _tree.get_item_at_position(mb.position)
			if item != null and _action_hitboxes.has(item):
				for box in _action_hitboxes[item]:
					var hit_rect := (box["rect"] as Rect2).grow(3.0)
					if hit_rect.has_point(mb.position):
						var aid := str(box.get("action_id", ""))
						if not aid.is_empty():
							_trigger_action(aid, [box["key"]])
							accept_event()
							return


func _on_tree_mouse_exited() -> void:
	if _hovered_action_item != null or not _hovered_action_id.is_empty():
		_hovered_action_item = null
		_hovered_action_id = ""
		if _tree != null:
			_tree.tooltip_text = ""
			_tree.queue_redraw()


func _on_draw_column_dividers() -> void:
	if _divider_overlay == null or _tree == null:
		return
	var cols := _tree.columns
	if cols <= 1:
		return

	var x := _get_tree_base_x()
	var h := _divider_overlay.size.y
	for c in range(cols - 1):
		x += float(_tree.get_column_width(c))
		_divider_overlay.draw_line(Vector2(x, 0.0), Vector2(x, h), column_divider_color, 1.0)


func _trigger_action(action_id: String, keys: Array) -> void:
	if keys.is_empty():
		return
	var act := _find_action(action_id)
	var warning_template := str(act.get("warning", ""))
	if not warning_template.is_empty():
		_pending_action_id = action_id
		_pending_action_keys = keys.duplicate()
		_confirm_dialog.title = "Warning: %s" % str(act.get("label", action_id))
		_confirm_dialog.dialog_text = warning_template % keys.size()
		_confirm_dialog.popup_centered()
		return

	action_requested.emit(action_id, keys)


func _find_action(action_id: String) -> Dictionary:
	for act in _actions:
		if str(act.get("id", "")) == action_id:
			return act
	return {}


func _on_confirm_approved() -> void:
	var aid := _pending_action_id
	var keys := _pending_action_keys.duplicate()
	_pending_action_id = ""
	_pending_action_keys.clear()
	if not aid.is_empty() and not keys.is_empty():
		action_requested.emit(aid, keys)


func _on_force_overwrite_confirmed() -> void:
	var keys := _pending_overwrite_keys.duplicate()
	_pending_overwrite_keys.clear()
	if not keys.is_empty():
		overwrite_requested.emit(keys)


func _on_backoff_canceled() -> void:
	_pending_overwrite_keys.clear()


func _on_prev_page() -> void:
	if _current_page > 0:
		_current_page -= 1
		_render_page()
		page_or_size_changed.emit()


func _on_next_page() -> void:
	if _current_page < _get_total_pages() - 1:
		_current_page += 1
		_render_page()
		page_or_size_changed.emit()


func _on_page_size_selected(index: int) -> void:
	_page_size = _opt_page_size.get_item_id(index)
	_current_page = 0
	_render_page()
	page_or_size_changed.emit()


func _make_icon(color: Color) -> ImageTexture:
	var img := Image.create(14, 14, false, Image.FORMAT_RGBA8)
	img.fill(color)
	return ImageTexture.create_from_image(img)
