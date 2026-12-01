extends Button
@export var input: LineEdit

func _on_pressed() -> void:
	var prompt := input.text
	input.clear()
	ToolMain.askAI(prompt)
