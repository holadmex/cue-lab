extends RefCounted
## Offline help: curated facts about this build, never an invented answer.
const ENTRIES := [
	[["table size", "medium table", "full table"], "Pick the table size in Settings. Snooker uses the full-size table."],
	[["snooker foul", "foul points"], "A snooker foul gives your opponent at least 4 points, or more if a higher ball was involved."],
	[["free ball"], "After a foul leaves you snookered, you get a free ball: pick any ball to play as if it were the one you need."],
	[["push out", "pushout"], "9-ball can offer a push-out after the break; your opponent then chooses who plays next."],
	[["black after red", "must pot black", "black compulsory"], "After a red you can pot any colour. Black is worth the most: 7 points."],
	[["squirt", "swerve", "throw"], "Spin can push the white slightly off line. COACH's gold marks already allow for it."],
	[["privacy", "delete account"], "The privacy policy is in Guide. Account options are in your profile."],
	[["coach", "ai coach"], "COACH shows you where to aim, what spin to use and how hard to hit. Line up the marks and shoot."],
	[["cue shop", "buy cue", "diamond", "oak"], "In Cue Shop you pick a cue you own or see how to get others. A cue you try with an ad lasts one session."],
	[["avatar", "profile", "picture", "username"], "Open your profile from the menu to change your character and name."],
	[["watch", "auto play", "autoplay"], "Watch shows two computer players. Quick Play is you against the computer."],
	[["difficulty", "easy", "medium", "beginner", "intermediate", "professional"], "Pick Easy, Medium or Professional before you start a game or tournament."],
	[["guide", "aiming", "aim line"], "Drag on the table to aim. GUIDE shows where the balls will go. COACH tells you the whole shot."],
	[["repeat", "retry", "try again"], "In a lesson, Try again puts the balls back. Play the next ball carries on from where the white stopped."],
	[["leave", "exit", "quit"], "Tap Leave to go back to the menu. Leaving a match can count as a loss."],
	[["offline", "internet", "connection"], "Practice works offline. If you bought AI COACH or Pro, COACH works offline too. Matches, tournaments, Friends Hangout and the Store need internet."],
	[["lesson", "lessons", "practice", "replay lesson"], "Open Lessons in Practice. Your first lesson is free. Each next one needs a short ad, or Pro or AI COACH."],
	[["spin panel", "cue panel", "red dot"], "Tap SPIN and drag the red dot to where the cue should hit the white. The ring shows COACH's choice and turns green when you match it."],
	[["ball colour", "ball color", "table colour", "table color"], "Pick the table colour in Settings. Ball colours depend on the game."],
	[["draw", "backspin", "reverse", "screw"], "Hit the white below centre and it comes back after the hit. Hit harder when the white is far from the ball."],
	[["follow", "topspin", "top spin"], "Hit the white above centre and it rolls on after the hit. Use power to choose how far."],
	[["side spin", "sidespin", "english", "left spin", "right spin"], "Hitting the white left or right changes how it bounces off a cushion. Check where the guide says it stops."],
	[["stun", "stop shot"], "Hit a little low so the white slides into the ball. On a straight shot it stops dead; on a cut it goes sideways."],
	[["roll", "rolling", "centre ball", "center ball"], "The white starts rolling on the cloth by itself. A middle hit does not always stop it."],
	[["bank", "cushion angle", "rail angle"], "BANK shows a ball bouncing off a cushion into a pocket. It comes off at about the same angle it went in."],
	[["tcp", "contact point"], "The Contact point lesson in Practice shows where to hit each ball."],
	[["finish", "position play", "next ball"], "The finish mark shows where the white will stop. Aim for an easy next shot, not a perfect spot."],
	[["power", "pace", "speed"], "Pull back and let go to shoot. Pull further to hit harder."],
	[["scratch", "cue ball foul"], "Potting the white is a foul. Your opponent gets the penalty for that game, usually ball in hand."],
	[["ball in hand", "move white"], "Ball in hand: drag the white anywhere allowed. After a foul on the break, and in snooker's D, the area is smaller."],
	[["nine ball", "9 ball", "9ball"], "In 9-ball, always hit the lowest number first. Pot the 9 legally to win."],
	[["snooker", "red before", "red then", "black after"], "Pot a red, then any colour, and repeat. When the reds are gone, pot the colours in order: yellow to black."],
	[["snooker points", "colour points", "color points"], "Snooker points: red 1, yellow 2, green 3, brown 4, blue 5, pink 6, black 7."],
	[["uk 8 ball", "uk 8", "red and yellow", "reds and yellows", "uk rules"], "Pot all your balls (red or yellow), then pot the black to win."],
	[["8 ball", "eight ball", "stripes", "solids"], "Pot all your balls (solids or stripes), then pot the 8 to win. Always hit your own ball first."],
	[["carbon", "cue reward"], "You can buy Carbon. Carbon you win is activated with an ad and lasts for a while."],
	[["streak", "streaks", "daily"], "Finish a match each day to keep your streak. Win 5 in a row to earn the Carbon cue."],
	[["tournament", "trophy", "cup"], "Win the quarter-final, semi-final and final to take the cup. Winning on Professional also earns Carbon."],
	[["restore", "purchase missing"], "Tap Restore purchases in the Store. Your items come back once the store confirms them."],
	[["unlock", "pro", "coach cost", "coach uses", "rewarded ad"], "Pro gives unlimited COACH. Without it you get free shots each day, and an ad gives 3 more."],
	[["online", "friend", "remote"], "Friends Hangout plays online. To use COACH in a friend game, your friend has to agree."],
	[["sound", "settings", "mute"], "Change the sound in Settings. Fouls still show on screen when sound is off."],
	[["break", "breaking"], "Break first. COACH helps from your next shot."],
	[["timer", "clock", "pause"], "The shot clock keeps running while you use COACH or ask a question."],
	[["safety", "snookered", "escape"], "When there is no good pot, COACH shows a safe shot or a way off the cushion to hit your ball."],
]
static var _norm_re: RegEx = null
static func normalise(q: String) -> String:
	if _norm_re == null:
		_norm_re = RegEx.new()
		_norm_re.compile("[^a-z0-9 ]")
	return " ".join(_norm_re.sub(q.to_lower(), " ", true).split(" ", false))

## Builds without a store or ads (TestFlight / offline app): answers that would talk about buying or ads.
const FREE_BUILD := {
	"carbon": "Every cue, Carbon too, is already yours in this version. Pick one in Cue Shop.",
	"cue shop": "In Cue Shop you can pick any cue. They are all free in this version.",
	"restore": "There is nothing to buy in this version, so nothing to restore.",
	"unlock": "COACH, BANK and every cue are already unlocked in this version.",
	"lesson": "Open Lessons in Practice. You can play and replay every lesson for free.",
	"offline": "Practice and this help work offline. Quick Play, tournaments and Friends Hangout need internet.",
}
## Ads-only builds (iOS v1.0): optional rewarded ads unlock trials/passes/replays; no in-app purchases yet.
const ADS_ONLY_BUILD := {
	"carbon": "Try Carbon for one session by watching an ad in Cue Shop, or win it for 24 hours from streaks and Professional tournaments.",
	"cue shop": "In Cue Shop you pick your cue, or watch an ad to try Carbon or Diamond for one session.",
	"restore": "There is nothing to buy in this version, so nothing to restore.",
	"unlock": "You get free COACH shots each day. Watch an ad for more COACH shots, BANK, cue trials or lesson replays.",
	"lesson": "Open Lessons in Practice. Your first lesson is free; each next one needs a short ad.",
	"offline": "Practice and this help work offline. Matches, Friends Hangout and ads need internet.",
}

## The game a question names ("uk 8 ball" is UK, not 8-ball), else the one picked in the help.
static func game_named(q: String, picked: String) -> String:
	var s := " " + q + " "
	if " uk " in s or "red and yellow" in s or "reds and yellows" in s:
		return "uk"
	if " 9 ball " in s or " nine ball " in s or " 9ball " in s:
		return "nine"
	if " 8 ball " in s or " eight ball " in s or " 8ball " in s:
		return "eight"
	if " snooker " in s:
		return "snooker"
	return picked

static func answer(question: String, game := "eight") -> String:
	var q := normalise(question.left(200))
	game = game_named(q, game)
	var overrides: Dictionary = {} if Shop.iap_enabled else (ADS_ONLY_BUILD if Shop.enabled else FREE_BUILD)
	if not overrides.is_empty() and "restore" in q:
		return overrides.restore
	if not overrides.is_empty() and (" purchase" in " " + q or " buy " in " " + q + " " or " unlock" in " " + q or "rewarded ad" in q or " ads " in " " + q + " "):
		return overrides.unlock
	if q.is_empty(): return "Ask about spin, rules, position, unlocks or settings."
	if "rail" in q or "cushion" in q:
		if "foul" in q or "must" in q or "no ball" in q:
			return "In snooker no ball has to reach a cushion (no after-contact rule). Just hit the right ball first." if game == "snooker" or "snooker" in q else "After you hit your ball, you must pot a ball or send a ball to a cushion, otherwise it is a foul."
	if q in ["rules", "foul", "fouls", "what are the rules", "what is a foul"]:
		return {"eight":"Hit your own group first, then pot a ball or reach a cushion. Pot all your balls before the 8.", "uk":"Hit your red or yellow first, then pot a ball or reach a cushion. Pot all yours before the black.", "nine":"Hit the lowest ball first, then pot a ball or reach a cushion. Pot the 9 legally to win.", "snooker":"Pot a red, then a colour. Hitting the wrong ball first or potting the white is a foul. No cushion is needed."}.get(game, "Choose a game to ask about its rules.")
	var best := 0.0
	var text := "I don't have a reliable offline answer for that. Try asking about spin, rules, position, unlocks or settings."
	for entry in ENTRIES:
		for keyword in entry[0]:
			var k: String = keyword
			var score := 0.0
			if (" " + k + " ") in (" " + q + " "):
				score = 10 + k.length()
			elif k.length() >= 5:
				# Conservative typo recovery: at most one edit in a whole keyword/token.
				for word in q.split(" "):
					if word.length() >= 5 and _one_edit(word, k): score = maxf(score, 1.0)
			if score > best:
				best = score
				text = entry[1]
				if not overrides.is_empty() and overrides.has(entry[0][0]):
					text = overrides[entry[0][0]]
	return text

static func _one_edit(a: String, b: String) -> bool:
	if abs(a.length() - b.length()) > 1: return false
	var i := 0
	var j := 0
	var edits := 0
	while i < a.length() and j < b.length():
		if a[i] == b[j]: i += 1; j += 1; continue
		edits += 1
		if edits > 1: return false
		if a.length() >= b.length(): i += 1
		if b.length() >= a.length(): j += 1
	return edits + (a.length()-i) + (b.length()-j) <= 1
