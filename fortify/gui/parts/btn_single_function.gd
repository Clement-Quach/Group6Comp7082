class_name ButtonSingleFunction
extends Button
@export var method_name: StringName = &""

func _ready() -> void:
	pressed.connect(_on_pressed)

func _on_pressed() -> void:
	GlobalLogger.InfoLog("%s was pressed with method: %s" % [name, method_name])
	if method_name.is_empty():
		return
	if not ToolMain.has_method(method_name):
		push_warning("ToolMain has no method named '%s'" % method_name)
		return
	ToolMain.call(method_name)
