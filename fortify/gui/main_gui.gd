extends Control

@onready var label = $output


# Called when the node enters the scene tree for the first time.
func _ready() -> void:
	pass
# Called every frame. 'delta' is the elapsed time since the previous frame.
func _process(delta: float) -> void:
	pass


func printToTerminal(input: String) -> void:
	var popup_terminal: TextEdit = find_popup_terminal(get_tree().root)
	if popup_terminal != null:
		print("printing to terminal: " + input)
		popup_terminal.text += input
		popup_terminal.scroll_vertical = popup_terminal.get_line_count()

	#print to main terminal regardless if you find the popup terminal or not
	label.text += input
	label.scroll_vertical = label.get_line_count()
	
	
func find_popup_terminal(node: Node) -> TextEdit:
	if node.name == "popupTerminal" and node is TextEdit:
		return node as TextEdit

	for child in node.get_children():
		var found := find_popup_terminal(child)
		if found != null:

			return found

	return null
