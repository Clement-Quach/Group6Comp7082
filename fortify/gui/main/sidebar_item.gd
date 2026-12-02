@tool
class_name SidebarItem
extends Button

signal item_selected(route_id: String)

@export var route_id: String = "":
	set(value):
		route_id = value
		_refresh_label_text()
		_sync_label_node()

@export var item_title: String = "":
	set(value):
		item_title = value
		_refresh_label_text()
		_sync_label_node()

@export var item_icon: Texture2D:
	set(value):
		item_icon = value
		_sync_icon_node()

@export var preview_expanded: bool = false:
	set(value):
		preview_expanded = value
		if Engine.is_editor_hint() and is_node_ready():
			set_expanded(preview_expanded, true)
			
@export var item_font_size: int = 16:
	set(value):
		item_font_size = value
		_sync_label_node()

const SLOT_SIZE := 80.0
const ICON_SIZE := 48.0
const ICON_OFFSET := (SLOT_SIZE - ICON_SIZE) * 0.5 # 16.0 px
const LABEL_LEFT_OFFSET := SLOT_SIZE + 8.0
const LABEL_WIPE_WIDTH := 140.0

var _label_text: String = ""
var _icon_rect: TextureRect
var _label_clip: Control
var _label: Label
var _wipe_tween: Tween


func _ready() -> void:
	toggle_mode = true
	mouse_filter = Control.MOUSE_FILTER_PASS
	clip_contents = false
	text = ""
	icon = null

	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	custom_minimum_size = Vector2(SLOT_SIZE, SLOT_SIZE)

	_ensure_icon_node()
	_ensure_label_node()

	_sync_icon_node()
	_refresh_label_text()
	_sync_label_node()

	if Engine.is_editor_hint():
		set_expanded(preview_expanded, true)
		return

	set_expanded(false, true)
	pressed.connect(_on_pressed)



func _ensure_icon_node() -> void:
	if _icon_rect and is_instance_valid(_icon_rect):
		_icon_rect.visible = true
		_icon_rect.modulate = Color.WHITE
		return

	_icon_rect = get_node_or_null("_SidebarItemIcon") as TextureRect
	if _icon_rect == null:
		_icon_rect = TextureRect.new()
		_icon_rect.name = "_SidebarItemIcon"
		_icon_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_icon_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		_icon_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		add_child(_icon_rect)

	_icon_rect.visible = true
	_icon_rect.modulate = Color.WHITE
	_icon_rect.custom_minimum_size = Vector2(ICON_SIZE, ICON_SIZE)
	_icon_rect.size = Vector2(ICON_SIZE, ICON_SIZE)
	_icon_rect.position = Vector2(ICON_OFFSET, ICON_OFFSET)


func _ensure_label_node() -> void:
	if _label and is_instance_valid(_label) and _label_clip and is_instance_valid(_label_clip):
		return

	_label_clip = get_node_or_null("_SidebarItemLabelClip") as Control
	if _label_clip == null:
		_label_clip = Control.new()
		_label_clip.name = "_SidebarItemLabelClip"
		_label_clip.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_label_clip.clip_contents = true
		add_child(_label_clip)

	_label_clip.position = Vector2(LABEL_LEFT_OFFSET, 0.0)
	_label_clip.size = Vector2(LABEL_WIPE_WIDTH, SLOT_SIZE)

	_label = _label_clip.get_node_or_null("_SidebarItemLabel") as Label
	if _label == null:
		_label = Label.new()
		_label.name = "_SidebarItemLabel"
		_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		add_child_label_to_clip()


func _sync_icon_node() -> void:
	_ensure_icon_node()
	_icon_rect.texture = item_icon


func _refresh_label_text() -> void:
	if item_title != "":
		_label_text = item_title
	elif not Engine.is_editor_hint() and route_id != "" and Navigation.ROUTES.has(route_id):
		_label_text = Navigation.ROUTES[route_id]["title"]
	else:
		_label_text = route_id.capitalize()


func _sync_label_node() -> void:
	if _label and is_instance_valid(_label):
		_label.text = _label_text
		if item_font_size > 0:
			_label.add_theme_font_size_override("font_size", item_font_size)
		else:
			_label.remove_theme_font_size_override("font_size")

func add_child_label_to_clip() -> void:
	if _label.get_parent() != _label_clip:
		if _label.get_parent():
			_label.get_parent().remove_child(_label)
		_label_clip.add_child(_label)

	# Keep label anchored at (0, 0) inside the clipping container so it wipes in-place
	_label.position = Vector2(0.0, 0.0)
	_label.size = Vector2(LABEL_WIPE_WIDTH, SLOT_SIZE)

func set_expanded(expanded: bool, immediate: bool = false) -> void:
	_ensure_icon_node()
	_ensure_label_node()
	_sync_icon_node()
	_sync_label_node()

	if _wipe_tween and _wipe_tween.is_valid():
		_wipe_tween.kill()

	if immediate:
		_label_clip.visible = expanded
		_label_clip.size.x = LABEL_WIPE_WIDTH if expanded else 0.0
		_label_clip.modulate.a = 1.0 if expanded else 0.0


func animate_expanded(expanded: bool, duration: float, _parent_tween: Tween = null) -> void:
	_ensure_icon_node()
	_ensure_label_node()
	_sync_icon_node()
	_sync_label_node()

	if _wipe_tween and _wipe_tween.is_valid():
		_wipe_tween.kill()

	if expanded:
		_label_clip.visible = true
		_label_clip.modulate.a = 1.0
		_label_clip.size.x = maxf(_label_clip.size.x, 0.0)
		_wipe_tween = create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		_wipe_tween.tween_property(_label_clip, "size:x", LABEL_WIPE_WIDTH, duration)
	else:
		# Fast, direct retract wipe/fade starting immediately when hover ends
		var retract_duration := minf(duration * 0.45, 0.1)
		_wipe_tween = create_tween().set_parallel(true).set_trans(Tween.TRANS_LINEAR).set_ease(Tween.EASE_IN)
		_wipe_tween.tween_property(_label_clip, "size:x", 0.0, retract_duration)
		_wipe_tween.tween_property(_label_clip, "modulate:a", 0.0, retract_duration)
		_wipe_tween.chain().tween_callback(func() -> void:
			if not expanded and is_instance_valid(_label_clip):
				_label_clip.visible = false
		)


func set_active_route(active_route_id: String) -> void:
	button_pressed = (route_id != "" and route_id == active_route_id)


func _on_pressed() -> void:
	if route_id == "":
		push_warning("SidebarItem '%s' has no route_id assigned." % name)
		button_pressed = false
		return

	if route_id == Navigation.current_route:
		button_pressed = true
		return

	item_selected.emit(route_id)
