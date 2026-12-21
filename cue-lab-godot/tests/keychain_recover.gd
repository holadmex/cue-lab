extends Node
## iPhone recovery (round 47): the account is kept in the iPhone Keychain, which stays when the app is deleted,
## so a reinstall gets the same name and friends back with no password, code or server question. The Keychain
## (native CueKeychain, iOS only) and Cognito are stood in for (Net.keychain_override, Net.cognito_hook).
var fails := 0
var users := {}        # lower username -> {u, p, name}
var asks := []
var net_down := false
const C := preload("res://core/net_check.gd")

class FakeKeychain extends RefCounted:
	var items := {}
	var broken := false      # writes fail (the Keychain locked, say)
	var unreadable := false  # reads fail (before the first unlock after a restart)
	var erase_fails := false
	var writes := 0
	func read(key: String):
		if unreadable:
			return null
		return str(items.get(key, ""))
	func write(key: String, value: String) -> bool:
		writes += 1
		if broken:
			return false
		items[key] = value
		return true
	func erase(key: String) -> bool:
		if erase_fails:
			return false
		items.erase(key)
		return true

var kc := FakeKeychain.new()

func check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		fails += 1

func server(obj: Dictionary) -> void:
	var m = C.parse_server(JSON.stringify(obj))
	if m != null:
		Net._on_message(m)

func cognito(target: String, body: Dictionary) -> Dictionary:
	match target:
		"SignUp":
			var low := str(body.Username).to_lower()
			if users.has(low):
				return {"ok": false, "code": "UsernameExistsException", "message": "User already exists"}
			users[low] = {"u": str(body.Username), "p": str(body.Password), "name": str(body.UserAttributes[0].Value)}
			return {"ok": true, "data": {}}
		"InitiateAuth":
			if net_down:
				return {"ok": false, "code": "Network", "message": "no connection"}
			var u: Dictionary = users.get(str(body.AuthParameters.USERNAME).to_lower(), {})
			if u.is_empty() or u.p != str(body.AuthParameters.PASSWORD):
				return {"ok": false, "code": "NotAuthorizedException", "message": "Incorrect username or password."}
			return {"ok": true, "data": {"AuthenticationResult": {"IdToken": "id-" + u.u, "AccessToken": "ac-" + u.u, "ExpiresIn": 3600}}}
		"UpdateUserAttributes":
			return {"ok": true, "data": {}}
		"DeleteUser":
			var who := str(body.AccessToken).trim_prefix("ac-").to_lower()
			users.erase(who)
			return {"ok": true, "data": {}}
	return {"ok": false, "code": "Unknown"}

func ask(msg: Dictionary) -> Dictionary:
	asks.append(msg)
	return {}

func kept() -> Dictionary:
	var d = JSON.parse_string(str(kc.items["account"])) if str(kc.items.get("account", "")).begins_with("{") else null
	return d if typeof(d) == TYPE_DICTIONARY else {}

## A reinstall on the same iPhone: the app's files and memory are gone, the Keychain stays.
func reinstall() -> void:
	if FileAccess.file_exists(Net.ACCOUNT_FILE):
		DirAccess.remove_absolute(Net.ACCOUNT_FILE)
	Net._session = {}
	Net.deleted = false
	Net._recover_tried = false
	Net.recovered_name = ""
	Net._kc_known = "-"
	Net.outbox = []

func _ready() -> void:
	Net.cognito_hook = cognito
	Net.ask_hook = ask
	Net.outbox = []
	Net.net_online = false
	Net._presence_next = 1e12
	App.OFFLINE = false
	Net.device_id_override = ""

	# --- only iPhone has a Keychain (the native class exists only in iOS builds)
	check(not ClassDB.class_exists("CueKeychain") and Net._keychain() == null, "off iPhone there is no Keychain (Android uses its own recovery)")
	Net.keychain_override = kc
	check(Net.device_lookup() == "", "an iPhone has no server lookup: nothing is left on the server")

	# --- a new iPhone player: the account goes into the Keychain as soon as it is made
	reinstall()
	check(await Net.register_profile("dmex") == "ok", "the iPhone creates dmex")
	check(kept().get("u") == "dmex" and kept().get("p") == users.dmex.p and kept().get("name") == "dmex", "the Keychain holds dmex's username, password and name")
	check(not kept().has("dev"), "and nothing else")

	# --- deleted and installed again: any name typed brings dmex back, with no server question
	reinstall()
	asks.clear()
	check(await Net.register_profile("someone_new") == "back" and Net.recovered_name == "dmex", "after a reinstall, Continue brings back dmex")
	check(Net._load_account().u == "dmex" and users.size() == 1 and asks.is_empty(), "same account, no new one, the server was not asked")

	# --- the profile screen fills in dmex
	reinstall()
	App.profile_name = "You"
	var host := Control.new()
	add_child(host)
	preload("res://scenes/ui/profile.gd").open(host, func(): pass, func(_e := false): pass, false, true)
	for i in 30:
		await get_tree().process_frame
	var edits := host.find_children("*", "LineEdit", true, false)
	check(edits.size() > 0 and edits[0].text == "dmex", "after a reinstall the profile screen fills in dmex (%s)" % (edits[0].text if edits.size() > 0 else "none"))
	var labels := host.find_children("*", "Label", true, false).map(func(l): return l.text)
	check(labels.any(func(t): return t.contains("Welcome back") and t.contains("dmex")), "and says welcome back")
	host.queue_free()

	# --- opening the app on the menu is enough
	reinstall()
	App.profile_name = "You"
	Net.net_online = true
	Net._status_t = 10.0
	for i in 20:
		await get_tree().process_frame
	check(App.profile_name == "dmex" and Net._load_account().u == "dmex", "a fresh install on the menu gets dmex back by itself (%s)" % App.profile_name)
	Net.net_online = false
	Net._presence_next = 1e12
	check(users.size() == 1, "still one account")

	# --- a rename goes into the Keychain too
	check(await Net.ensure_account("Dmex Pro") == "ok", "dmex renames itself")
	check(kept().get("name") == "Dmex Pro" and kept().get("u") == "dmex", "the Keychain has the new name")

	# --- the network is down at the reinstall: the account is kept, not dropped
	reinstall()
	net_down = true
	check(await Net.register_profile("typed") == "back" and Net._load_account().u == "dmex", "no network: dmex is still brought back")
	net_down = false
	check(await Net.ensure_account("Dmex Pro") == "ok", "and signs in later")

	# --- iPhone players from before this version: their Keychain copy is made when they go online
	kc.items.clear()
	Net._kc_known = "-"
	server({"t": "me", "tag": "dmex", "name": "Dmex Pro"})
	check(kept().get("u") == "dmex", "an account made before round 47 is put in the Keychain once online")
	check(Net.outbox.is_empty(), "and nothing is sent to the server for it")
	var w := kc.writes
	server({"t": "me", "tag": "dmex", "name": "Dmex Pro"})
	check(kc.writes == w, "it is not written again on every message")

	# --- the Keychain refuses a write: no crash, and it is tried again later
	kc.items.clear()
	Net._kc_known = "-"
	kc.broken = true
	server({"t": "me", "tag": "dmex", "name": "Dmex Pro"})
	kc.broken = false
	server({"t": "me", "tag": "dmex", "name": "Dmex Pro"})
	check(kept().get("u") == "dmex", "a failed write is tried again")

	# --- the Keychain cannot be read yet (before the first unlock): no new account, and it is asked again (first review)
	reinstall()
	kc.unreadable = true
	var n_users := users.size()
	check(await Net.register_profile("brandnew") == "fail", "an unreadable Keychain is not taken for no account")
	check(users.size() == n_users and not Net.has_account() and kept().get("u") == "dmex", "nothing is made and the Keychain copy is kept")
	check(not Net._recover_tried, "and it is asked again later")
	kc.unreadable = false
	check(await Net.register_profile("brandnew") == "back" and Net.recovered_name == "Dmex Pro", "once readable, dmex comes back")

	# --- a "me" message with no account file never erases the Keychain copy (second review)
	var keep_kc: Dictionary = kc.items.duplicate()
	DirAccess.remove_absolute(Net.ACCOUNT_FILE)
	Net._kc_known = "-"
	Net._remember_device()
	check(kept().get("u") == "dmex", "no account file: the Keychain copy is left alone")
	kc.items = keep_kc
	Net._save_account({"u": "dmex", "p": users.dmex.p, "name": "Dmex Pro"})

	# --- the account deleted on the server while the app is open: the Keychain copy goes too (second review)
	var saved_user: Dictionary = users.dmex.duplicate()
	users.erase("dmex")
	Net._session = {}
	check(await Net.ensure_account("Dmex Pro") == "gone", "signing in finds the account gone")
	check(kept().is_empty(), "and the Keychain copy is removed")
	users["dmex"] = saved_user
	Net._save_account({"u": "dmex", "p": saved_user.p, "name": "Dmex Pro"})

	# --- the start-up tidy is really run at start (second review)
	var src: String = Net.get_script().source_code
	var ready_body := src.substr(src.find("func _ready()"), 400)
	check(ready_body.contains("_tidy_keychain()"), "Net._ready runs _tidy_keychain")

	# --- rubbish in the Keychain is ignored
	reinstall()
	var good: String = kc.read("account")
	for bad in ["", "not json", "{}", "{\"u\":\"x\"}", "[1,2]"]:
		kc.items["account"] = bad
		Net._recover_tried = false
		check((await Net.recover_account()).is_empty() and not Net.has_account(), "a Keychain holding %s brings nothing back" % JSON.stringify(bad))
	kc.items["account"] = good

	# --- deleted on the server since: not brought back; the Keychain copy is removed and a new account is made
	reinstall()
	var old_p: String = users.dmex.p
	users.erase("dmex")
	check((await Net.recover_account()).is_empty() and not Net.has_account(), "a deleted account does not come back")
	check(kept().is_empty(), "and its Keychain copy is removed")
	reinstall()
	check(await Net.register_profile("dmex") == "ok" and Net.recovered_name == "", "dmex can then be made again")
	check(kept().get("u") == "dmex" and kept().get("p") != old_p, "as a new account, in the Keychain")

	# --- "Delete online account" removes the Keychain copy, so a reinstall starts fresh
	kc.erase_fails = true
	check(await Net.delete_account(), "the player deletes the online account")
	check(not kept().is_empty(), "(the Keychain refuses the erase this time)")
	kc.erase_fails = false
	Net._tidy_keychain()   # the next start
	check(kept().is_empty() and not users.has("dmex"), "the Keychain copy is gone at the next start")
	reinstall()
	check((await Net.recover_account()).is_empty(), "a reinstall after deleting brings nothing back")

	# --- an account saved with no name: the Keychain keeps the username as its name
	Net._kc_known = "-"
	Net._keep_in_keychain({"u": "solo", "p": "pw", "name": ""})
	check(kept().get("name") == "solo", "a blank name is kept as the username")
	kc.items["account"] = JSON.stringify({"u": "solo", "p": "pw", "name": ""})
	check(Net._from_keychain().get("name") == "solo", "and read back as the username")

	# --- the offline build never asks
	reinstall()
	kc.items["account"] = good
	App.OFFLINE = true
	check((await Net.recover_account()).is_empty() and not Net.has_account(), "offline build: nothing")
	App.OFFLINE = false
	kc.items.clear()

	Net.keychain_override = null
	Net.cognito_hook = null
	Net.ask_hook = null
	Net.outbox = null
	print("KEYCHAIN_RECOVER " + ("PASS" if fails == 0 else "FAILED %d" % fails))
	get_tree().quit(0 if fails == 0 else 1)
