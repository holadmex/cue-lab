extends Node
## Windowed only: screenshots of the AI COACH chat in a match (left panel) for a visual check.
## godot --path . res://tests/coach_chat_shot.tscn
func _ready() -> void:
	App.profile_name = "CoachTest"
	App.launch = {"game": "snooker", "mode": "cpu", "level": "medium", "cue": "oak"}
	var g: Node3D = load("res://scenes/game/game.tscn").instantiate()
	add_child(g)
	await get_tree().create_timer(1.5).timeout
	g.hud.coach_button.visible = true
	g.ai.assistance.open()
	g.ai.assistance.input.text = "How does backspin work?"
	g.ai.assistance.submit_question()
	g.ai.assistance.panel.ask("Free ball")
	await get_tree().create_timer(0.5).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("res://qa/coach-help/game-help.png")
	print("saved game-help.png")
	get_tree().quit(0)
