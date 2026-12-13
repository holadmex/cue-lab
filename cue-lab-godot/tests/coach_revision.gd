extends Node
const L = preload("res://scenes/game/lessons.gd")
var fails := 0
func check(ok: bool, label: String) -> void:
	print(("PASS " if ok else "FAIL ") + label)
	if not ok: fails += 1
func _ready() -> void:
	check(L.finish_tolerance({}, 1.0) >= 12.0, "nearby finishes allowed")
	check(L.finish_tolerance({"spread": 100.0}, 1.0) <= 18.0, "finish allowance bounded")
	check(L.position_matches({"c": 27.0}, {"c": 27.0}, 25.0), "recommended position passes its own review")
	check(not L.position_matches({"c": 60.0}, {"c": 20.0}, 25.0), "poor next shot still fails")
	get_tree().quit(1 if fails else 0)
