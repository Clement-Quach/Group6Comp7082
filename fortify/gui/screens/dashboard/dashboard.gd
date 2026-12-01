extends ScreenBase

@export var terminal_slot: Control
var terminal: UITerminal

func attach_terminal(term: UITerminal) -> void:
	terminal = term
	if terminal == null or terminal_slot == null:
		return
	if terminal.get_parent() != terminal_slot:
		terminal.reparent(terminal_slot)
