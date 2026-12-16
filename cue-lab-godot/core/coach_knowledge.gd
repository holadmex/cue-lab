extends RefCounted
## Offline help: curated facts about this build, never an invented answer.
const ENTRIES := [
	[["table size", "medium table", "full table"], "Choose Table size in Settings; standard snooker uses the full-size table."],
	[["snooker foul", "foul points"], "A snooker foul awards at least four points; a higher-value ball involved can increase the penalty."],
	[["free ball"], "When snooker's referee awards a free ball, nominate a replacement for the ball on."],
	[["push out", "pushout"], "9-ball can offer a push-out after the break; your opponent then chooses who plays next."],
	[["black after red", "must pot black", "black compulsory"], "Black is optional after a red: any colour is allowed; black is worth the most, seven points."],
	[["squirt", "swerve", "throw"], "This build mainly teaches spin through cushion rebounds; real cues can also deflect or swerve the white."],
	[["privacy", "delete account"], "Find Privacy policy in Guide; account controls are in your profile."],
	[["coach", "ai coach"], "COACH suggests checked aim, spin and pace after the break; you line up the marks and take the shot."],
	[["cue shop", "buy cue", "diamond", "oak"], "Cue Shop lets you choose owned cues or view available purchases; an ad cue trial lasts one session."],
	[["avatar", "profile", "picture", "username"], "Open your profile from the menu or Settings to choose your character and player name."],
	[["watch", "auto play", "autoplay"], "Watch shows a game between computer players; Quick Play puts you against a computer opponent."],
	[["difficulty", "easy", "medium", "beginner", "intermediate", "professional"], "Choose Easy, Medium or Professional before starting a computer game or tournament."],
	[["guide", "aiming", "aim line"], "Drag the cloth to aim; GUIDE shows contact and ball direction, while COACH suggests a complete shot."],
	[["repeat", "retry", "try again"], "In a lesson, Try again restores the drill; Play the next ball continues from your actual finish."],
	[["leave", "exit", "quit"], "Use the in-game leave control to return to the menu; leaving a match can count as a loss."],
	[["offline", "internet", "connection"], "Offline play is available in Practice; paid AI COACH / Pro owners can also use AI COACH offline. Matches, tournaments, Friends Hangout and Store need a connection."],
	[["lesson", "lessons", "practice", "replay lesson"], "Open Lessons in Practice; your first completed lesson is free, and each next lesson starts with an optional rewarded ad (or Pro / AI COACH)."],
	[["spin panel", "cue panel", "red dot"], "Open SPIN and drag the red dot to set tip contact; the target ring shows COACH's suggested setting and turns green when matched."],
	[["ball colour", "ball color", "table colour", "table color"], "Choose a table colour in Settings; ball colours follow the selected game."],
	[["draw", "backspin", "reverse", "screw"], "Hit below centre: backspin can bring the white back after contact; distance and pace matter."],
	[["follow", "topspin", "top spin"], "Hit above centre to carry the white forward after contact; adjust pace for the next ball."],
	[["side spin", "sidespin", "english", "left spin", "right spin"], "Side spin changes the rebound from a cushion; compare the predicted finish before shooting."],
	[["stun", "stop shot"], "Stun means no forward or backward roll at contact; a square hit stops, a cut sends the white sideways."],
	[["roll", "rolling", "centre ball", "center ball"], "Cloth friction makes the white roll naturally; centre-tip contact does not guarantee a stop shot."],
	[["bank", "cushion angle", "rail angle"], "BANK previews an object-ball rebound into a pocket; equal-angle geometry is only a starting estimate."],
	[["tcp", "contact point"], "Contact point guidance is built directly into COACH Lessons in Practice."],
	[["finish", "position play", "next ball"], "The finish marker predicts the white's resting place; aim for a usable next shot, not an exact spot."],
	[["power", "pace", "speed"], "Pull and release POWER; more pace changes travel, cushion rebounds and how much spin survives."],
	[["scratch", "cue ball foul"], "Potting the white is a cue-ball foul; the opponent receives the game's applicable penalty or placement."],
	[["ball in hand", "move white"], "Move the white within the allowed placement area; break placement and snooker's D have restrictions."],
	[["nine ball", "9 ball", "9ball"], "In 9-ball, hit the lowest numbered ball first; a legal pot of the 9 wins."],
	[["snooker", "red before", "red then", "black after"], "Alternate red and any colour; after the final red and its colour, clear yellow through black in order."],
	[["snooker points", "colour points", "color points"], "Snooker: red 1, yellow 2, green 3, brown 4, blue 5, pink 6, black 7."],
	[["uk 8 ball", "uk 8", "red and yellow", "reds and yellows", "uk rules"], "Clear your red or yellow group, then pot black legally; follow the foul notice for the next turn."],
	[["8 ball", "eight ball", "stripes", "solids"], "Clear your assigned group, then pot the 8 legally; hit a legal target first."],
	[["carbon", "cue reward"], "Carbon can be bought; earned Carbon rewards are activated with an ad for temporary access."],
	[["streak", "streaks", "daily"], "A finished match keeps your daily streak; five eligible wins in a row earn a Carbon reward."],
	[["tournament", "trophy", "cup"], "Win quarter-final, semi-final and final to take the cup; a Professional title also earns a Carbon reward."],
	[["restore", "purchase missing"], "Use Restore purchases in the Store; ownership is restored only after the store confirms it."],
	[["unlock", "pro", "coach cost", "coach uses", "rewarded ad"], "Pro includes unlimited COACH; otherwise use daily free shots or an available rewarded ad for three shots."],
	[["online", "friend", "remote"], "Play with Friends connects online; match COACH requires your friend's consent, but this help works offline."],
	[["sound", "settings", "mute"], "Change sound in Settings; foul notices remain visible when sound is muted."],
	[["break", "breaking"], "Break first in a match; COACH plans position shots after the break."],
	[["timer", "clock", "pause"], "The shot clock keeps running while you use COACH or ask a question."],
	[["safety", "snookered", "escape"], "When no reliable pot is available, COACH can suggest a checked safety or cushion escape."],
]
static var _norm_re: RegEx = null
static func normalise(q: String) -> String:
	if _norm_re == null:
		_norm_re = RegEx.new()
		_norm_re.compile("[^a-z0-9 ]")
	return " ".join(_norm_re.sub(q.to_lower(), " ", true).split(" ", false))

## Builds without a store or ads (TestFlight / offline app): answers that would talk about buying or ads.
const FREE_BUILD := {
	"carbon": "Every cue, Carbon included, is already yours in this version; pick it in Cue Shop.",
	"cue shop": "Cue Shop lets you pick any cue; every cue is available in this version.",
	"restore": "There is nothing to buy in this version, so there is nothing to restore.",
	"unlock": "COACH, BANK and every cue are already unlocked in this version.",
	"lesson": "Open COACH lessons in Practice; every lesson can be played and replayed for free.",
	"offline": "Practice and this help work offline; Quick Play, Tournaments and Friends Hangout need a connection.",
}
## Ads-only builds (iOS v1.0): optional rewarded ads unlock trials/passes/replays; no in-app purchases yet.
const ADS_ONLY_BUILD := {
	"carbon": "Carbon can be tried for 1 session with a rewarded ad in Cue Shop, or earned for 24 hours from Streaks and Professional tournaments.",
	"cue shop": "Cue Shop lets you pick owned cues or try Carbon and Diamond for one session with an optional rewarded ad.",
	"restore": "There are no in-app purchases in this version, so there is nothing to restore.",
	"unlock": "Daily COACH shots are free online; extra COACH shots, BANK passes, cue trials, and lesson replays unlock with optional rewarded ads.",
	"lesson": "Open Lessons in Practice; your first completed lesson is free, and each next lesson uses an optional rewarded ad.",
	"offline": "Practice and this help work offline; matches, Friends Hangout and rewarded ads need a connection.",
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
			return "Snooker has no after-contact cushion requirement; hit the ball on first." if game == "snooker" or "snooker" in q else "After legal first contact, pot a ball or make a ball reach a cushion; otherwise it is a foul."
	if q in ["rules", "foul", "fouls", "what are the rules", "what is a foul"]:
		return {"eight":"Hit your legal group first; pot or reach a cushion, then clear your group before the 8.", "uk":"Hit your red or yellow group first; pot or reach a cushion, then clear your group before black.", "nine":"Hit the lowest ball first; pot or reach a cushion. A legal pot of the 9 wins.", "snooker":"Play red then colour; wrong first contact or potting the white is a foul. No cushion contact is required."}.get(game, "Choose a game to ask about its rules.")
	var best := 0.0
	var text := "I don't have a reliable offline answer; try spin, rules, position, unlocks or settings."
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
