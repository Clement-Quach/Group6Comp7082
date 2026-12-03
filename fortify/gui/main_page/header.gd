extends Control

@export var title_label: Label

func _ready() -> void:
	Navigation.route_changed.connect(_on_route_changed)
	if Navigation.current_route != "":
		title_label.text = Navigation.ROUTES[Navigation.current_route]["title"]


func _on_route_changed(_route_id: String, title: String) -> void:
	title_label.text = title
