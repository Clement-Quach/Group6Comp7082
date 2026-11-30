
extends Button

func _on_pressed() -> void:
	disabled = true
	text = "Generating Report..."

	await ToolMain.generateReport()

	text = "Generate Scan Report"
	disabled = false
