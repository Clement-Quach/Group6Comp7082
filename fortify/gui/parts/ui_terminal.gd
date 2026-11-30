@tool
extends TextEdit
class_name UITerminal

@export var persistent: bool = false:
	set(value):
		persistent = value
		if Engine.is_editor_hint():
			return
		if persistent:
			_connect_signal()
		elif not is_inside_tree():
			_disconnect_signal()


func _init() -> void:
	if not Engine.is_editor_hint() and persistent:
		call_deferred("_connect_signal")


func _ready() -> void:
	_connect_signal()
	call_deferred("_sync_scroll")


func _enter_tree() -> void:
	if persistent:
		_connect_signal()
	call_deferred("_sync_scroll")


func _exit_tree() -> void:
	if not persistent:
		_disconnect_signal()


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		_disconnect_signal()


func _connect_signal() -> void:
	if Engine.is_editor_hint():
		return
	if ToolMain == null or not is_instance_valid(ToolMain):
		return
	if not ToolMain.has_signal("terminal_printed"):
		return
	if not ToolMain.terminal_printed.is_connected(_on_terminal_printed):
		ToolMain.terminal_printed.connect(_on_terminal_printed)


func _disconnect_signal() -> void:
	if Engine.is_editor_hint():
		return
	if ToolMain == null or not is_instance_valid(ToolMain):
		return
	if not ToolMain.has_signal("terminal_printed"):
		return
	if ToolMain.terminal_printed.is_connected(_on_terminal_printed):
		ToolMain.terminal_printed.disconnect(_on_terminal_printed)


func _on_terminal_printed(input: String) -> void:
	if not is_instance_valid(self):
		return
	if not persistent and not is_inside_tree():
		return
	text += input
	if is_inside_tree() and is_node_ready():
		_sync_scroll()


func _sync_scroll() -> void:
	if not is_instance_valid(self) or not is_inside_tree() or not is_node_ready():
		return
	scroll_vertical = get_line_count()
