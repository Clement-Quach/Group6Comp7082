@tool
class_name SidebarHeader
extends Button

@export var item_title: String = "":
	set(value):
		item_title = value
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
			
@export var title_font_size: int = 20:
	set(value):
		title_font_size = value
		_sync_label_node()

@onready var home_button:SidebarItem = $"../Home"

const SLOT_SIZE := 80.0
const ICON_SIZE := 80.0
const ICON_OFFSET := (SLOT_SIZE - ICON_SIZE) * 0.5 # 0.0 px
const LABEL_LEFT_OFFSET := SLOT_SIZE + 8.0
const LABEL_WIPE_WIDTH := 140.0

var _icon_rect: TextureRect
var _label_clip: Control
var _label: Label
var _wipe_tween: Tween


func _ready() -> void:
	toggle_mode = false
	mouse_filter = Control.MOUSE_FILTER_PASS
	clip_contents = false
	text = ""
	icon = null

	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	custom_minimum_size = Vector2(SLOT_SIZE, SLOT_SIZE)

	_ensure_icon_node()
	_ensure_label_node()

	_sync_icon_node()
	_sync_label_node()

	if Engine.is_editor_hint():
		set_expanded(preview_expanded, true)
		return

	set_expanded(false, true)
	
	pressed.connect(_on_pressed)

func _on_pressed() -> void:
	home_button._on_pressed()
	
func _ensure_icon_node() -> void:
	if _icon_rect and is_instance_valid(_icon_rect):
		_icon_rect.visible = true
		_icon_rect.modulate = Color.WHITE
		return

	_icon_rect = get_node_or_null("_SidebarHeaderIcon") as TextureRect
	if _icon_rect == null:
		_icon_rect = TextureRect.new()
		_icon_rect.name = "_SidebarHeaderIcon"
		_icon_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_icon_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		_icon_rect.stretch_mode = TextureRect.STRETCH_SCALE
		add_child(_icon_rect)

	_icon_rect.visible = true
	_icon_rect.modulate = Color.WHITE
	_icon_rect.custom_minimum_size = Vector2(ICON_SIZE, ICON_SIZE)
	_icon_rect.size = Vector2(ICON_SIZE, ICON_SIZE)
	_icon_rect.position = Vector2(ICON_OFFSET, ICON_OFFSET)


func _ensure_label_node() -> void:
	_label_clip = get_node_or_null("_SidebarHeaderLabelClip") as Control
	if _label_clip == null:
		_label_clip = Control.new()
		_label_clip.name = "_SidebarHeaderLabelClip"
		_label_clip.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(_label_clip)

	_label_clip.clip_contents = true
	_label_clip.position = Vector2(LABEL_LEFT_OFFSET, 0.0)
	_label_clip.size = Vector2(LABEL_WIPE_WIDTH, SLOT_SIZE)
	_label_clip.z_index = 2

	_label = _label_clip.get_node_or_null("_SidebarHeaderLabel") as Label
	if _label == null:
		_label = Label.new()
		_label.name = "_SidebarHeaderLabel"
		_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_label_clip.add_child(_label)

	_label.visible = true
	_label.modulate = Color.WHITE
	_label.add_theme_color_override("font_color", Color.WHITE)
	_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_label.position = Vector2.ZERO
	_label.custom_minimum_size = Vector2(LABEL_WIPE_WIDTH, SLOT_SIZE)
	_label.size = Vector2(LABEL_WIPE_WIDTH, SLOT_SIZE)

func _sync_icon_node() -> void:
	_ensure_icon_node()
	_icon_rect.texture = item_icon


func _sync_label_node() -> void:
	_ensure_label_node()
	_label.text = item_title
	if title_font_size > 0:
		_label.add_theme_font_size_override("font_size", title_font_size)
	else:
		_label.remove_theme_font_size_override("font_size")


func set_expanded(expanded: bool, immediate: bool = false) -> void:
	_ensure_icon_node()
	_ensure_label_node()
	_sync_icon_node()
	_sync_label_node()

	if _wipe_tween and _wipe_tween.is_valid():
		_wipe_tween.kill()

	if immediate:
		_label_clip.visible = expanded
		_label_clip.size = Vector2(LABEL_WIPE_WIDTH if expanded else 0.0, SLOT_SIZE)
		_label_clip.modulate = Color(1.0, 1.0, 1.0, 1.0 if expanded else 0.0)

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
		_label_clip.size = Vector2(0.0, SLOT_SIZE)
		_wipe_tween = create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		_wipe_tween.tween_property(_label_clip, "size:x", LABEL_WIPE_WIDTH, duration)
	else:
		var retract_duration := minf(duration * 0.45, 0.1)
		_wipe_tween = create_tween().set_parallel(true).set_trans(Tween.TRANS_LINEAR).set_ease(Tween.EASE_IN)
		_wipe_tween.tween_property(_label_clip, "size:x", 0.0, retract_duration)
		_wipe_tween.tween_property(_label_clip, "modulate:a", 0.0, retract_duration)
		_wipe_tween.chain().tween_callback(func() -> void:
			if not expanded and is_instance_valid(_label_clip):
				_label_clip.visible = false
		)
