extends Node
const KB = preload("res://core/coach_knowledge.gd")
const AI = preload("res://scenes/game/coach_ai.gd")
var fails := 0
func check(ok: bool, text: String) -> void:
	print(("PASS " if ok else "FAIL ") + text)
	if not ok: fails += 1
func _ready() -> void:
	for row in [["How does backspin work?","eight","below centre"], ["backspim","eight","below centre"], ["Must a ball hit a cushion?","snooker","no after-contact"], ["Must a ball hit a cushion?","eight","otherwise it is a foul"], ["snooker points","snooker","black 7"], ["snooker","snooker","any colour"], ["restore my purchases","eight","confirms"], ["how to earn carbon","eight","activated with an ad"], ["quantum teleportation","eight","reliable offline answer"], ["pizza toppings","eight","reliable offline answer"], ["Must a ball hit a cushion in 8 ball?","snooker","otherwise it is a foul"], ["what are the rules in 9 ball","eight","9-ball"], ["nine ball rules","snooker","lowest"], ["uk 8 ball rules","eight","red or yellow"], ["good luck with the break","eight","Break first"]]:
		check(row[2] in KB.answer(row[0],row[1]), "offline: " + row[0])
	# store-free build (iPhone for now): nothing about ads or buying
	Shop.enabled = false
	for row in [["how to earn carbon","already yours"], ["replay a lesson","for free"], ["restore my purchases","nothing to buy"], ["buy diamond","unlocked"], ["no internet","needs a connection"]]:
		var a: String = KB.answer(row[0], "eight")
		check(row[1] in a and not ("ad " in a + " " or "purchase" in a), "free build: " + row[0])
	Shop.enabled = true
	var saved := {"plan":{"id":3,"pot":3,"kind":"pot","power":40.0,"top":0.0,"side":0.0,"finish":{"x":50.0,"y":50.0}},"power":60.0,"top":0.0,"side":0.0}
	var result := {"events":[{"type":"contact","balls":[0,3]}],"end":[{"id":0,"active":true,"x":50.0,"y":50.0},{"id":3,"active":false}]}
	check("60%" in AI.review_line(saved,result,{}) and "40%" in AI.review_line(saved,result,{}), "review compares actual and suggested pace")
	check(AI.review_line(saved,result,{"winner":"cpu","message":"Early 8-ball"}).begins_with("Frame lost"), "lost frame is not praised as a pot")
	check("Wrong ball" in AI.review_line(saved,result,{"foul":"Wrong ball first"}), "foul takes priority over a pot")
	result.end[1].active = true
	check(AI.review_line(saved,result,{}).begins_with("Missed"), "no false pot claim")
	result.end[0].active = false
	check("white went in" in AI.review_line(saved,result,{}), "scratch review")
	print("coach help/review failures ",fails)
	get_tree().quit(1 if fails else 0)
