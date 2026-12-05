extends Control

@export var items_container: Control
@export var collapsed_width: float = 80.0
@export var expanded_width: float = 220.0
@export var anim_duration: float = 0.2
# True if a parent container sizes this control; false if manually positioned.
@export var driven_by_parent_container: bool = true

var _items: Array[SidebarItem] = []
var _is_expanded: bool = false
var _width_tween: Tween


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	_apply_width_immediate(collapsed_width)

	mouse_entered.connect(func() -> void: _set_sidebar_expanded(true))
	mouse_exited.connect(_on_mouse_exited)

	_collect_items()
	for item: SidebarItem in _items:
		item.item_selected.connect(Navigation.navigate_to)
		item.set_expanded(false, true)

	Navigation.route_changed.connect(func(route_id: String, _title: String) -> void: _sync_items(route_id))
	_sync_items(Navigation.current_route)


func _collect_items() -> void:
	_items.clear()
	var root: Node = items_container if items_container != null else self
	for child: Node in root.find_children("*", "SidebarItem", true, false):
		if child is SidebarItem:
			_items.append(child)


## Collapses the sidebar when the mouse exits outside its global bounds.
##
## Guards against spurious `mouse_exited` emissions while the cursor remains
## inside `get_global_rect()`.
func _on_mouse_exited() -> void:
	if not get_global_rect().has_point(get_global_mouse_position()):
		_set_sidebar_expanded(false)


## Animates the sidebar and its child items between collapsed and expanded widths.
##
## No-ops when `expanded` matches `_is_expanded`; cancels any active tween,
## tweens `custom_minimum_size:x` or `size:x` based on
## `driven_by_parent_container`, and triggers `animate_expanded` on each item.
func _set_sidebar_expanded(expanded: bool) -> void:
	if _is_expanded == expanded:
		return
	_is_expanded = expanded

	if _width_tween and _width_tween.is_valid():
		_width_tween.kill()

	var target_width := expanded_width if expanded else collapsed_width
	var duration := anim_duration if expanded else minf(anim_duration * 0.5, 0.1)
	var trans := Tween.TRANS_CUBIC if expanded else Tween.TRANS_LINEAR
	var ease := Tween.EASE_OUT if expanded else Tween.EASE_IN

	_width_tween = create_tween().set_parallel(true).set_trans(trans).set_ease(ease)
	var width_prop := "custom_minimum_size:x" if driven_by_parent_container else "size:x"
	_width_tween.tween_property(self, width_prop, target_width, duration)

	for item: SidebarItem in _items:
		item.animate_expanded(expanded, anim_duration, _width_tween)


func _apply_width_immediate(w: float) -> void:
	if driven_by_parent_container:
		custom_minimum_size.x = w
	else:
		size.x = w


func _sync_items(active_route_id: String) -> void:
	for item: SidebarItem in _items:
		item.set_active_route(active_route_id)
