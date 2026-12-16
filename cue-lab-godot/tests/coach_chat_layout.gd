extends Node
## AI COACH on the menu, ChatGPT-style: suggestions and past chats in a column on the left, the chat on the right;
## chats are saved and can be opened again. Windowed with out=DIR it saves a picture.
const CHAT := preload("res://scenes/ui/coach_chat.gd")
var fails := 0
func check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok: fails += 1

func _ready() -> void:
	var out := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("out="): out = a.substr(4)
	App.OFFLINE = true
	# keep a developer's real chat history: set it aside and put it back at the end
	var saved := FileAccess.get_file_as_string(CHAT.HISTORY) if FileAccess.file_exists(CHAT.HISTORY) else ""
	DirAccess.remove_absolute(ProjectSettings.globalize_path(CHAT.HISTORY))
	var menu: Control = load("res://scenes/menu/menu.tscn").instantiate()
	add_child(menu)
	await get_tree().create_timer(1.0).timeout
	menu._open("coach")
	await get_tree().create_timer(0.6).timeout
	var chat = menu.find_child("CoachChat", true, false)
	var side: Control = menu.find_child("CoachSidebar", true, false)
	check(chat != null and side != null, "the chat has a left column")
	var log_rect: Rect2 = chat._scroll.get_global_rect()
	check(side.get_global_rect().end.x <= log_rect.position.x, "the column is on the left of the conversation")
	check(chat.get_global_rect().end.x <= get_viewport().get_visible_rect().size.x + 1, "the chat fits on screen")
	var topics: Node = menu.find_child("CoachTopics", true, false)
	check(topics is VBoxContainer and topics.get_child_count() >= 6, "suggestions are a list in the column")
	check(menu.find_child("NewChat", true, false) != null, "New chat is in the column")
	var hist: Node = menu.find_child("CoachHistory", true, false)
	check(hist.get_child_count() == 1 and hist.get_child(0) is Label, "no chats yet: a short hint")
	(topics.get_child(0) as Button).pressed.emit()
	chat.ask("What is a foul?")
	await get_tree().process_frame
	await get_tree().process_frame
	check(chat._chats.size() == 1 and chat._chats[0].title == "Backspin" and chat._chats[0].msgs.size() == 2, "the chat is saved under its first question")
	check(hist.get_child_count() == 2 and (hist.get_child(0).get_child(0) as Button).text.contains("Backspin"), "it shows in Your chats")
	(menu.find_child("NewChat", true, false) as Button).pressed.emit()
	chat.ask("Snooker points")
	await get_tree().process_frame
	await get_tree().process_frame
	check(chat._chats.size() == 2 and chat._chats[0].title == "Snooker points", "a new chat goes to the top of the list")
	if out != "" and DisplayServer.get_name() != "headless":
		get_viewport().get_texture().get_image().save_png(out.path_join("coach_chat.png"))
	await get_tree().create_timer(1.0).timeout
	(menu.find_child("Game_snooker", true, false) as BaseButton).pressed.emit()
	chat._open_chat(1)
	await get_tree().process_frame
	check((menu.find_child("Game_eight", true, false) as BaseButton).button_pressed, "the game tab follows the reopened chat")
	var texts := ""
	for n in chat._log.get_children():
		texts += (n.get_meta("text") as Label).text + "\n" if n.has_meta("text") else ""
	check("What is a foul?" in texts and "Backspin" in texts and not ("Snooker points" in texts), "tapping a saved chat opens its messages")
	var again = CHAT.new()
	add_child(again)
	again.setup("eight", false)
	check(again._chats.size() == 2, "chats are still there next time")
	again.queue_free()
	# delete: one chat (two taps), then all
	var del: Button = chat.find_child("DeleteChat_0", true, false)
	check(del != null and chat.find_child("ClearChats", true, false) != null, "each saved chat has a delete button, plus Clear all chats")
	if del != null:
		del.pressed.emit()
		check(chat._chats.size() == 2 and del.text == "Delete", "first tap on delete only asks")
		del.pressed.emit()
		await get_tree().process_frame
		check(chat._chats.size() == 1 and chat._chats[0].title == "Backspin" and chat._current == 0, "second tap deletes that chat; the open chat stays open")
	if out != "" and DisplayServer.get_name() != "headless":
		var d0 = chat.find_child("DeleteChat_0", true, false)
		if d0 != null: d0.pressed.emit()
		await get_tree().process_frame
		get_viewport().get_texture().get_image().save_png(out.path_join("coach_chat_delete.png"))
		await get_tree().create_timer(2.0).timeout
		chat._fill_history()
		await get_tree().process_frame
	var clear: Button = chat.find_child("ClearChats", true, false)
	if clear != null:
		clear.pressed.emit()
		check(chat._chats.size() == 1, "first tap on Clear all only asks")
		clear.pressed.emit()
		await get_tree().process_frame
		check(chat._chats.is_empty() and chat._current == -1, "second tap clears every chat and starts fresh")
		var gone = CHAT.new()
		add_child(gone)
		gone.setup("eight", false)
		check(gone._chats.is_empty(), "cleared chats stay gone next time")
		gone.queue_free()
	var small = CHAT.new()
	add_child(small)
	small.setup("eight", true)
	check(small.find_child("CoachSidebar", true, false) == null and small._topics is HBoxContainer, "the in-match panel keeps its one-row suggestions")
	small.queue_free()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(CHAT.HISTORY))
	if saved != "":
		var f := FileAccess.open(CHAT.HISTORY, FileAccess.WRITE)
		f.store_string(saved)
		f.close()
	print("coach chat layout failures %d" % fails)
	get_tree().quit(1 if fails else 0)
