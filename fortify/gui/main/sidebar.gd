extends Control

@export var items_container: Control
@export var collapsed_width: float = 80.0
@export var expanded_width: float = 220.0
@export var anim_duration: float = 0.2
## True if a parent container (like HBoxContainer) sizes this sidebar; false if manually anchored/positioned.
@export var driven_by_parent_container: bool = true

var _items: Array[SidebarItem] = []
var _headers: Array[SidebarHeader] = []
var _is_expanded: bool = false
var _width_tween: Tween


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	_apply_width_immediate(collapsed_width)

	mouse_entered.connect(_on_mouse_entered)
	mouse_exited.connect(_on_mouse_exited)

	_collect_sidebar_items(items_container)

	for item: SidebarItem in _items:
		item.item_selected.connect(_on_item_selected)
		item.set_expanded(false, true)

	for header: SidebarHeader in _headers:
		header.set_expanded(false, true)

	Navigation.route_changed.connect(_on_route_changed)
	_sync_items(Navigation.current_route)


func _collect_sidebar_items(root: Node) -> void:
	_items.clear()
	_headers.clear()

	var search_root: Node = root if root != null else self
	for child: Node in search_root.find_children("*", "", true, false):
		if child is SidebarItem:
			_items.append(child)
		elif child is SidebarHeader:
			_headers.append(child)

	# Also check direct children/descendants of self if items_container was set to a sub-container
	if search_root != self:
		for child: Node in find_children("*", "SidebarHeader", true, false):
			if child is SidebarHeader and not _headers.has(child):
				_headers.append(child)

func _on_mouse_entered() -> void:
	_set_sidebar_expanded(true)


func _on_mouse_exited() -> void:
	if get_global_rect().has_point(get_global_mouse_position()):
		return
	_set_sidebar_expanded(false)


func _set_sidebar_expanded(expanded: bool) -> void:
	if _is_expanded == expanded:
		return
	_is_expanded = expanded

	var target_width := expanded_width if expanded else collapsed_width
	if _width_tween and _width_tween.is_valid():
		_width_tween.kill()

	var duration := anim_duration if expanded else minf(anim_duration * 0.5, 0.1)
	var trans := Tween.TRANS_CUBIC if expanded else Tween.TRANS_LINEAR
	var ease := Tween.EASE_OUT if expanded else Tween.EASE_IN

	_width_tween = create_tween()
	_width_tween.set_parallel(true)
	_width_tween.set_trans(trans)
	_width_tween.set_ease(ease)

	if driven_by_parent_container:
		_width_tween.tween_property(self, "custom_minimum_size:x", target_width, anim_duration)
	else:
		_width_tween.tween_property(self, "size:x", target_width, anim_duration)

	for item: SidebarItem in _items:
		item.animate_expanded(expanded, anim_duration, _width_tween)

	for header: SidebarHeader in _headers:
		header.animate_expanded(expanded, anim_duration, _width_tween)


func _apply_width_immediate(w: float) -> void:
	if driven_by_parent_container:
		custom_minimum_size.x = w
	else:
		size.x = w


func _on_item_selected(route_id: String) -> void:
	Navigation.navigate_to(route_id)


func _on_route_changed(route_id: String, _title: String) -> void:
	_sync_items(route_id)


func _sync_items(active_route_id: String) -> void:
	for item: SidebarItem in _items:
		item.set_active_route(active_route_id)
