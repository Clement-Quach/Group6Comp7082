extends Control

# Route ID where `shared_terminal` is shown and attached to the active view.
const TERMINAL_ROUTE := "dashboard"

@export var content_container: Control
@export var shared_terminal: UITerminal
@export var fallback_terminal_parent: Control

var _active_view: Node = null


func _ready() -> void:
	if shared_terminal != null and is_instance_valid(shared_terminal):
		shared_terminal.visible = false
	Navigation.route_changed.connect(_on_route_changed)
	Navigation.navigate_to("dashboard")


## Replaces the active route view and toggles/attaches the shared terminal.
##
## Reparents `shared_terminal` to `fallback_terminal_parent` and queues the
## previous view for deletion before instantiating `route_id`'s scene into
## `content_container`; shows `shared_terminal` on `TERMINAL_ROUTE` and calls
## `attach_terminal` on the new view if available.
func _on_route_changed(route_id: String, _title: String) -> void:
	if _active_view != null:
		if shared_terminal != null and is_instance_valid(shared_terminal):
			if fallback_terminal_parent != null and shared_terminal.get_parent() != fallback_terminal_parent:
				shared_terminal.reparent(fallback_terminal_parent)
		_active_view.queue_free()
		_active_view = null

	var scene_path: String = Navigation.ROUTES[route_id]["scene"]
	var packed_scene: PackedScene = load(scene_path)
	if packed_scene == null:
		push_error("Failed to load scene at: %s" % scene_path)
		return

	_active_view = packed_scene.instantiate()
	content_container.add_child(_active_view)

	if shared_terminal != null and is_instance_valid(shared_terminal):
		var use_terminal := route_id == TERMINAL_ROUTE
		shared_terminal.visible = use_terminal
		if use_terminal and _active_view.has_method("attach_terminal"):
			_active_view.attach_terminal(shared_terminal)
