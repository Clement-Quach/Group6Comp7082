@tool
class_name SidebarItem
extends Button
## Collapsible navigation button displaying a padded icon and wipe-animated label.
##
## Builds internal icon and clipped label nodes at runtime or in `@tool`
## preview, resolves label text from `item_title`, `Navigation.ROUTES`, or
## `route_id`, and animates label reveal/retract when expanded or collapsed.

signal item_selected(route_id: String)

const LABEL_GAP := 8.0
# Maximum clipped width of the label container when expanded.
const LABEL_WIPE_WIDTH := 140.0

@export var route_id: String = "":
	set(value):
		route_id = value
		_sync_label()

@export var item_title: String = "":
	set(value):
		item_title = value
		_sync_label()

@export var item_icon: Texture2D:
	set(value):
		item_icon = value
		_sync_icon()

@export var icon_size: float = 48.0:
	set(value):
		icon_size = maxf(value, 0.0)
		_sync_layout()

@export var icon_padding: float = 16.0:
	set(value):
		icon_padding = maxf(value, 0.0)
		_sync_layout()

@export var item_font_size: int = 16:
	set(value):
		item_font_size = value
		_sync_label()

@export var preview_expanded: bool = false:
	set(value):
		preview_expanded = value
		if Engine.is_editor_hint() and is_node_ready():
			set_expanded(preview_expanded, true)

var _icon_rect: TextureRect
var _label_clip: Control
var _label: Label
var _wipe_tween: Tween


func _slot_size() -> float:
	return icon_size + icon_padding * 2.0


func _ready() -> void:
	toggle_mode = true
	mouse_filter = Control.MOUSE_FILTER_PASS
	clip_contents = false
	text = ""
	icon = null
	size_flags_horizontal = Control.SIZE_EXPAND_FILL

	_build_internal_nodes()
	_sync_layout()
	_sync_icon()
	_sync_label()

	if Engine.is_editor_hint():
		set_expanded(preview_expanded, true)
		return

	set_expanded(false, true)
	pressed.connect(_on_pressed)


func _build_internal_nodes() -> void:
	_icon_rect = get_node_or_null("_SidebarItemIcon") as TextureRect
	if _icon_rect == null:
		_icon_rect = TextureRect.new()
		_icon_rect.name = "_SidebarItemIcon"
		_icon_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_icon_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		_icon_rect.stretch_mode = TextureRect.STRETCH_SCALE
		add_child(_icon_rect)

	_label_clip = get_node_or_null("_SidebarItemLabelClip") as Control
	if _label_clip == null:
		_label_clip = Control.new()
		_label_clip.name = "_SidebarItemLabelClip"
		_label_clip.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_label_clip.clip_contents = true
		add_child(_label_clip)

	_label = _label_clip.get_node_or_null("_SidebarItemLabel") as Label
	if _label == null:
		_label = Label.new()
		_label.name = "_SidebarItemLabel"
		_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		_label_clip.add_child(_label)


func _sync_layout() -> void:
	if not is_node_ready():
		return
	var slot := _slot_size()
	custom_minimum_size = Vector2(slot, slot)
	_sync_icon()

	var current_width := _label_clip.size.x if _label_clip.visible else 0.0
	_label_clip.position = Vector2(slot + LABEL_GAP, 0.0)
	_label_clip.size = Vector2(current_width, slot)
	_label.position = Vector2.ZERO
	_label.size = Vector2(LABEL_WIPE_WIDTH, slot)


func _sync_icon() -> void:
	if not is_node_ready():
		return
	var vec := Vector2(icon_size, icon_size)
	_icon_rect.texture = item_icon
	_icon_rect.position = Vector2(icon_padding, icon_padding)
	_icon_rect.custom_minimum_size = vec
	_icon_rect.size = vec


func _resolve_label_text() -> String:
	if item_title != "":
		return item_title
	if not Engine.is_editor_hint() and route_id != "" and Navigation.ROUTES.has(route_id):
		return Navigation.ROUTES[route_id]["title"]
	return route_id.capitalize()


func _sync_label() -> void:
	if not is_node_ready():
		return
	_label.text = _resolve_label_text()
	if item_font_size > 0:
		_label.add_theme_font_size_override("font_size", item_font_size)
	else:
		_label.remove_theme_font_size_override("font_size")


## Expands or collapses the label immediately or with a default animation.
##
## When `immediate` is false, delegates to `animate_expanded(expanded, 0.2)`;
## otherwise cancels any running tween and snaps visibility, clip width, and
## alpha directly.
func set_expanded(expanded: bool, immediate: bool = false) -> void:
	if not immediate:
		animate_expanded(expanded, 0.2)
		return

	if _wipe_tween and _wipe_tween.is_valid():
		_wipe_tween.kill()

	_label_clip.visible = expanded
	_label_clip.size.x = LABEL_WIPE_WIDTH if expanded else 0.0
	_label_clip.modulate.a = 1.0 if expanded else 0.0


## Tweens the label clip container open or closed over `duration` seconds.
##
## Replaces any active `_wipe_tween`; expands `size:x` to `LABEL_WIPE_WIDTH`
## with cubic ease-out, or collapses `size:x` and fades `modulate:a` to 0
## over `min(duration * 0.45, 0.1)` seconds before hiding `_label_clip`.
func animate_expanded(expanded: bool, duration: float, _parent_tween: Tween = null) -> void:
	if _wipe_tween and _wipe_tween.is_valid():
		_wipe_tween.kill()

	if expanded:
		_label_clip.visible = true
		_label_clip.modulate.a = 1.0
		_wipe_tween = create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		_wipe_tween.tween_property(_label_clip, "size:x", LABEL_WIPE_WIDTH, duration)
	else:
		var retract_time := minf(duration * 0.45, 0.1)
		_wipe_tween = create_tween().set_parallel(true).set_trans(Tween.TRANS_LINEAR).set_ease(Tween.EASE_IN)
		_wipe_tween.tween_property(_label_clip, "size:x", 0.0, retract_time)
		_wipe_tween.tween_property(_label_clip, "modulate:a", 0.0, retract_time)
		_wipe_tween.chain().tween_callback(func() -> void:
			if not expanded and is_node_ready():
				_label_clip.visible = false
		)


func set_active_route(active_route_id: String) -> void:
	button_pressed = route_id != "" and route_id == active_route_id


## Handles button presses, enforcing `route_id` presence and emitting `item_selected`.
##
## Warns and clears `button_pressed` if `route_id` is empty, keeps
## `button_pressed` true if already on `Navigation.current_route`, or emits
## `item_selected(route_id)` for a new route.
func _on_pressed() -> void:
	if route_id == "":
		push_warning("SidebarItem '%s' has no route_id assigned." % name)
		button_pressed = false
		return

	if route_id == Navigation.current_route:
		button_pressed = true
		return

	item_selected.emit(route_id)
