extends Node
var fails := 0
func check(ok: bool, text: String) -> void:
	print(("PASS " if ok else "FAIL ")+text)
	if not ok: fails += 1
func _ready() -> void:
	App.profile_name = "CoachTest"
	var menu = load("res://scenes/menu/menu.tscn").instantiate()
	add_child(menu)
	await get_tree().process_frame
	var button = menu.find_child("Menu_coach",true,false)
	check(button != null, "AI COACH in menu column")
	check(button.get_global_rect().end.y < get_viewport().get_visible_rect().size.y, "menu coach fits below other entries")
	button.pressed.emit()
	check(menu._popup != null, "menu coach opens")
	var field = menu.find_child("CoachQuestion",true,false)
	var reply = menu.find_child("CoachAnswer",true,false)
	field.text = "How does backspin work?"
	field.text_submitted.emit(field.text)
	reply = menu.find_child("CoachAnswer",true,false)
	check("below centre" in reply.text,"menu question answered offline")
	var games = menu.find_child("CoachHelpGame",true,false)
	games.get_node("Game_snooker").pressed.emit()
	field.text = "Must a ball hit a rail?"
	field.text_submitted.emit(field.text)
	reply = menu.find_child("CoachAnswer",true,false)
	var chat = menu.find_child("CoachChat",true,false)
	await get_tree().create_timer(0.3).timeout
	check(chat.get_global_rect().end.x <= get_viewport().get_visible_rect().size.x + 1, "drawer fits on screen")
	check(field.get_global_rect().end.y < get_viewport().get_visible_rect().size.y * 0.45, "ask box in the top half (phone keyboard)")
	check(field.text == "", "ask box clears after a question")
	check("no after-contact" in reply.text,"menu uses selected game's rules")
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png("res://qa/coach-help/menu-help.png")
	menu._close()
	check(menu._popup == null,"menu help exits")
	print("menu help failures ",fails)
	get_tree().quit(1 if fails else 0)
