extends Node

signal route_changed(route_id: String, title: String)

const PATH := "res://gui/screens/"

const ROUTES: Dictionary = {
	"dashboard": {
		"title": "Dashboard",
		"scene": PATH + "dashboard/dashboard.tscn",
	},
	"encryption": {
		"title": "Encryption",
		"scene": PATH + "encryption_screen/encryption_screen.tscn",
	},
	"file_backup": {
		"title": "File Backup",
		"scene": PATH + "file_backup_screen/file_backup_screen.tscn",
	},
	"metrics": {
		"title": "Metrics",
		"scene": PATH + "metrics_screen/metrics_screen.tscn",
	},
	"network_tool": {
		"title": "Network Tools",
		"scene": PATH + "network_tool_screen/network_tool_screen.tscn",
	},
	"quarantine": {
		"title": "Quarantine",
		"scene": PATH + "quarantine_screen/quarantine_screen.tscn",
	},
	"virus_check": {
		"title": "Virus Check",
		"scene": PATH + "virus_check_screen/virus_check_screen.tscn",
	},
	"file_integrity": {
		"title": "File Integrity",
		"scene": PATH + "file_integrity/file_integrity_screen.tscn",
	},
}

var current_route: String = ""


## Switches to a new screen route and emits `route_changed` if valid and changed.
##
## Logs a warning and returns without changing state if `route_id` is not in
## `ROUTES`, or no-ops if `route_id` already matches `current_route`; updates
## `current_route` and emits `route_changed(route_id, info["title"])` otherwise.
func navigate_to(route_id: String) -> void:
	if not ROUTES.has(route_id):
		push_warning("Unknown route requested: %s" % route_id)
		return
	if route_id == current_route:
		return

	current_route = route_id
	var info: Dictionary = ROUTES[route_id]
	route_changed.emit(route_id, info["title"])
