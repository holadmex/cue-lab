extends Node
## Quitting while a language is on (first review 2026-12-16): the engine aborted on exit (code 134) because it
## still held the script-made translation. Passes when the process ends with code 0.
## godot --headless --path . res://tests/i18n_quit.tscn
func _ready() -> void:
	App.I18n.apply("pt")
	await get_tree().process_frame
	print("i18n_quit: quitting with Portuguese on (PASS when the exit code is 0)")
	get_tree().quit(0)
