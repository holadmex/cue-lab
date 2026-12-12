extends Node
func _ready() -> void:
	App.set_profile("QaHost", "p3")
	var tok: String = await Net.id_token()
	print("PROBE token len ", tok.length())
	var f := FileAccess.open("/tmp/claude-1000/s/064312768553/scratchpad/tok.txt", FileAccess.WRITE)
	f.store_string(tok)
	f.close()
	var p := WebSocketPeer.new()
	print("PROBE connect ", p.connect_to_url(Net.SERVER + "/?token=" + tok.uri_encode()))
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 10000:
		p.poll()
		var st := p.get_ready_state()
		if st == WebSocketPeer.STATE_OPEN:
			print("PROBE open")
			break
		if st == WebSocketPeer.STATE_CLOSED:
			print("PROBE closed code=%d reason=%s" % [p.get_close_code(), p.get_close_reason()])
			break
		await get_tree().process_frame
	print("PROBE state ", p.get_ready_state())
	get_tree().quit()
