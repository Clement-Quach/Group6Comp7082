@tool
class_name VirusDBPopup
extends ScreenBase

signal closed

@export var _controller: VirusDBController


func _ready() -> void:
	visible = false
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	super._ready()

	if _controller != null and not _controller.close_requested.is_connected(close_overlay):
		_controller.close_requested.connect(close_overlay)


func open_overlay() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	if _controller != null:
		_controller.reload_table()
	show()
	move_to_front()


func close_overlay() -> void:
	hide()
	closed.emit()
