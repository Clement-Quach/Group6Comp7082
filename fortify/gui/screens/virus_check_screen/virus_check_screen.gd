@tool
extends ScreenBase

const QUARANTINE_OVERLAY_SCENE := preload("res://gui/screens/virus_check_screen/quarantine/quarantine_popup.tscn")
const VIRUS_DB_OVERLAY_SCENE := preload("res://gui/screens/virus_check_screen/virus_db/virus_db_popup.tscn")


@export var overlay_host: Control
@export var open_quarantine_button: Button
@export var open_virus_db_button: Button

var _quarantine_overlay: QuarantinePopup
var _virus_db_overlay: VirusDbPopup

func _ready() -> void:
	if open_quarantine_button != null:
		open_quarantine_button.pressed.connect(open_quarantine_popup)
	if open_virus_db_button != null:
		open_virus_db_button.pressed.connect(open_virus_db_popup)


func open_quarantine_popup() -> void:
	var host := overlay_host if overlay_host != null else self
	if _quarantine_overlay == null:
		_quarantine_overlay = QUARANTINE_OVERLAY_SCENE.instantiate()
		host.add_child(_quarantine_overlay)
	elif _quarantine_overlay.get_parent() != host:
		_quarantine_overlay.reparent(host)

	_quarantine_overlay.open_overlay()
	
func open_virus_db_popup() -> void:
	var host := overlay_host if overlay_host != null else self
	if _virus_db_overlay == null:
		_virus_db_overlay = VIRUS_DB_OVERLAY_SCENE.instantiate()
		host.add_child(_virus_db_overlay)
	elif _virus_db_overlay.get_parent() != host:
		_virus_db_overlay.reparent(host)

	_virus_db_overlay.open_overlay()
