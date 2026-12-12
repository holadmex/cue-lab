extends Node
## Checks net_check.gd against the app's online.mjs / seededRandom / makeRack answers (tests/net_parity.json).
func _ready() -> void:
	var C = load("res://core/net_check.gd")
	var out := {}
	var r: Callable = C.seeded_random("K7MPQ2XZ:1")
	out.rand = [r.call(), r.call(), r.call(), r.call(), r.call()]
	for g in ["eight", "nine", "uk"]:
		var k: Dictionary = Rules.make_rack(g, C.seeded_random("K7MPQ2XZ"))
		out["rack_" + g] = k.objects.map(func(b): return int(b.id))
	out.names = ["Ayo <b>", "  ", "Zoë-1 !!", "abcdefghijklmnopqrstu"].map(func(n): return C.clean_name(n))
	out.tags = ["Ola-X2Z", "ola-x1z", "zoë-abc", "a b-abc"].map(func(n): return C.clean_tag(n))
	var moves = JSON.parse_string('[{"n":1,"kind":"shot","angle":10,"power":50,"cue":{"x":1,"y":2}},{"n":1,"kind":"shot","angle":10,"power":50},{"n":1.5,"kind":"aim","angle":1,"power":1,"cue":{"x":1,"y":1}},{"n":2,"kind":"net","call":"rtt:123"},{"n":2,"kind":"choice","call":"emo:8"},{"n":3,"kind":"state","m":{"turn":"cpu","scores":{"human":1,"cpu":2}},"end":[{"id":0,"x":1,"y":1,"active":true}]},{"n":3,"kind":"state","end":[{"id":0,"x":1,"y":1,"active":true,"z":1}]}]')
	out.moves = moves.map(func(d): return C.check_move(d))
	out.state = C.clean_state(JSON.parse_string('{"turn":"human","winner":null,"groups":{"human":"solids","cpu":"stripes"},"foul":"Wrong ball hit first","respot":[9],"phase":"bad","v":3,"ballInHand":true,"junk":1}'))
	print("GD ", JSON.stringify(out))
	print("VU ", [C.valid_username("Ayo"), C.valid_username("You"), C.valid_username("player 2"), C.valid_username("A")])
	get_tree().quit()
