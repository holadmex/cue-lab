extends Node
## Online parity: every phone must deal the same rack and accept / clean the same messages, whatever app version it
## runs. Compares net_check.gd and Rules.make_rack with the saved answers in tests/fixtures/net_parity.json (see its
## _source: most come from the old JS client; review 2026-12-16 found this test only printed and never compared).
func _ready() -> void:
	var C = load("res://core/net_check.gd")
	var out := {}
	var r: Callable = C.seeded_random("K7MPQ2XZ:1")
	out.rand = [r.call(), r.call(), r.call(), r.call(), r.call()]
	for g in ["eight", "nine", "uk"]:
		var k: Dictionary = Rules.make_rack(g, C.seeded_random("K7MPQ2XZ"))
		out["rack_" + g] = k.objects.map(func(b): return int(b.id))
	out.names = ["Ayo <b>", "  ", "Zoë-1 !!", "abcdefghijklmnopqrstu"].map(func(n): return C.clean_name(n))
	out.tags = ["Ola-X2Z", "ola-x1z", "zoë-abc", "a b-abc", "Dmex", "x"].map(func(n): return C.clean_tag(n))
	var moves = JSON.parse_string('[{"n":1,"kind":"shot","angle":10,"power":50,"cue":{"x":1,"y":2}},{"n":1,"kind":"shot","angle":10,"power":50},{"n":1.5,"kind":"aim","angle":1,"power":1,"cue":{"x":1,"y":1}},{"n":2,"kind":"net","call":"rtt:123"},{"n":2,"kind":"choice","call":"emo:8"},{"n":3,"kind":"state","m":{"turn":"cpu","scores":{"human":1,"cpu":2}},"end":[{"id":0,"x":1,"y":1,"active":true}]},{"n":3,"kind":"state","end":[{"id":0,"x":1,"y":1,"active":true,"z":1}]}]')
	out.moves = moves.map(func(d): return C.check_move(d))
	out.state = C.clean_state(JSON.parse_string('{"turn":"human","winner":null,"groups":{"human":"solids","cpu":"stripes"},"foul":"Wrong ball hit first","respot":[9],"phase":"bad","v":3,"ballInHand":true,"junk":1}'))
	out.valid = [C.valid_username("Ayo"), C.valid_username("You"), C.valid_username("player 2"), C.valid_username("A")]
	print("GD ", JSON.stringify(out))
	var fails := 0
	var raw := FileAccess.get_file_as_string("res://tests/fixtures/net_parity.json")
	var parsed = JSON.parse_string(raw) if raw != "" else null
	var want: Dictionary = parsed if parsed is Dictionary else {}
	if want.keys().filter(func(k): return not str(k).begins_with("_")).size() < 9:
		print("FAIL the parity fixture is missing or incomplete")
		fails += 1
	for k in want:
		if k.begins_with("_"):
			continue
		# JSON numbers come back as floats: compare through JSON text, floats to 1e-12 for the random stream
		var ok: bool
		if k == "rand":
			ok = out.rand.size() == want.rand.size() and range(want.rand.size()).all(func(j): return absf(float(out.rand[j]) - float(want.rand[j])) < 1e-12)
		else:
			ok = JSON.stringify(JSON.parse_string(JSON.stringify(out.get(k))), "", true) == JSON.stringify(want[k], "", true)
		print(("PASS " if ok else "FAIL ") + k + ("" if ok else ": got %s, want %s" % [JSON.stringify(out.get(k)), JSON.stringify(want[k])]))
		if not ok: fails += 1
	print("net_parity failures=%d" % fails)
	get_tree().quit(1 if fails else 0)
