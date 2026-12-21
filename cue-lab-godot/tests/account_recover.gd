extends Node
## Same-phone recovery (round 46): a reinstall on the same phone gets its account back (same name, friends,
## records) with no password or code; another phone typing that name is still told it is taken, unless the
## name has been unused for 3 months and the server frees it. Cognito and the recovery link are stood in for
## (Net.cognito_hook, Net.ask_hook); the server side is tested in infra/play/recover.test.cjs.
var fails := 0
var users := {}        # lower username -> {u, p, name}
var devices := {}      # lookup -> sealed (the server's d# rows)
var dormant := {}      # lower username -> true: the server would free it
var asks := []
var ask_down := false   # the recovery link cannot be reached
var net_down := false   # Cognito sign-in fails for the network only
const C := preload("res://core/net_check.gd")

## A message from the server, the way the app reads it (parse_server, then the dispatcher).
func server(obj: Dictionary) -> void:
	var m = C.parse_server(JSON.stringify(obj))
	if m != null:
		Net._on_message(m)

func check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		fails += 1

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
	if ask_down:
		return {}
	if msg.a == "recover":
		var lk := Net.device_lookup()
		return {"t": "recovered", "sealed": devices[lk]} if devices.has(lk) else {"t": "recovered"}
	if msg.a == "free":
		var low := str(msg.name).to_lower()
		if not users.has(low):
			return {"t": "freed", "ok": true}
		if dormant.has(low):
			users.erase(low)
			return {"t": "freed", "ok": true}
		return {"t": "freed", "ok": false}
	return {}

## Net's messages to the server: device rows are kept like the server keeps them.
func deliver() -> Array:
	var out := []
	for text in Net.outbox:
		var m = JSON.parse_string(text)
		out.append(m)
		if m.a == "device":
			devices[m.lookup] = m.sealed
	Net.outbox.clear()
	return out

## A reinstall: the app's files are gone, the phone (its ID) and the server stay.
func reinstall(phone_id: String) -> void:
	if FileAccess.file_exists(Net.ACCOUNT_FILE):
		DirAccess.remove_absolute(Net.ACCOUNT_FILE)
	Net._session = {}
	Net.deleted = false
	Net._recover_tried = false
	Net.recovered_name = ""
	Net.device_id_override = phone_id

func _ready() -> void:
	Net.cognito_hook = cognito
	Net.ask_hook = ask
	Net.outbox = []
	App.OFFLINE = false

	# --- only Android phones use it for now (iPhone's ID changes when the app is deleted)
	Net.device_id_override = ""
	check(Net.device_lookup() == "" and not OS.has_feature("android"), "off Android there is no lookup (no recovery, as before)")

	# --- Android only, and the build kind keeps the test and local apps (one signing key, one Android ID) apart
	var has := func(tags: Array): return func(t): return t in tags
	check(Net.id_for("abc", has.call(["android", "store_prod"])) == "abc|store_prod", "the Play app's ID")
	check(Net.id_for("abc", has.call(["android", "local_dev"])) != Net.id_for("abc", has.call(["android", "local_offline"])), "the test and local apps on one phone have different IDs")
	check(Net.id_for("abc", has.call(["ios", "ios_testflight"])) == "" and Net.id_for("", has.call(["android"])) == "", "iPhone, or no ID: none")

	# --- the lock: only the same phone can open what it left
	Net.device_id_override = "phone-A-android-id"
	var lk_a := Net.device_lookup()
	check(lk_a.length() == 64 and lk_a == Net.device_lookup(), "a phone's lookup is a steady 64-hex hash")
	var sealed := Net._seal({"u": "dmex", "p": "pw-123", "name": "dmex"})
	check(not sealed.contains("pw-123") and not sealed.contains("dmex"), "the sealed account shows neither name nor password")
	check(Net._unseal(sealed) == {"u": "dmex", "p": "pw-123", "name": "dmex"}, "the same phone opens it")
	Net.device_id_override = "phone-B-android-id"
	check(Net.device_lookup() != lk_a, "another phone has another lookup")
	check(Net._unseal(sealed).is_empty(), "another phone cannot open it")
	check(Net._unseal("not-base64!!").is_empty() and Net._unseal("").is_empty(), "rubbish does not open")

	# --- phone A makes "dmex" and, once online, leaves its account for a reinstall
	reinstall("phone-A-android-id")
	check(await Net.register_profile("dmex") == "ok", "phone A creates dmex")
	server({"t": "me", "tag": "dmex", "name": "dmex"})
	var sent := deliver()
	check(sent.size() == 1 and sent[0].a == "device" and sent[0].lookup == lk_a, "online, phone A leaves its account under its lookup")
	check(Net._unseal(devices.get(lk_a, "")).get("u") == "dmex", "what it left is dmex's account")
	server({"t": "device", "ok": true})
	server({"t": "me", "tag": "dmex", "name": "dmex"})
	check(deliver().is_empty(), "once the server has it, it is not sent again (its reply read through parse_server)")

	# --- phone A reinstalls: the profile screen finds the account and fills in the name
	reinstall("phone-A-android-id")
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
	check(Net.has_account() and Net._load_account().u == "dmex", "the account is back on the phone, signed in")
	check(users.size() == 1, "no new account was made")
	host.queue_free()

	# --- phone A reinstalls and just opens the app (menu, no name yet): dmex comes back by itself
	reinstall("phone-A-android-id")
	App.profile_name = "You"
	Net.net_online = true
	Net._status_t = 10.0
	for i in 20:
		await get_tree().process_frame
	check(Net.has_account() and Net._load_account().u == "dmex" and App.profile_name == "dmex", "a fresh install on the menu gets dmex back by itself (%s)" % App.profile_name)
	check(users.size() == 1, "still no new account")
	# closed before Save: the account is back but the profile still says "You"; the account's name is used
	App.profile_name = "You"
	Net._status_t = 10.0
	for i in 5:
		await get_tree().process_frame
	check(App.profile_name == "dmex", "an account brought back but not saved gets its own name (%s)" % App.profile_name)
	Net.net_online = false   # no real link from here on
	Net._presence_next = 1e12

	# --- phone A reinstalls and types a name before the screen found it: it is still dmex, not a new account
	reinstall("phone-A-android-id")
	check(await Net.register_profile("dmex") == "back" and Net.recovered_name == "dmex", "typing dmex on the same phone signs back in")
	reinstall("phone-A-android-id")
	check(await Net.register_profile("someone_else") == "back" and Net.recovered_name == "dmex", "any name typed on the same phone brings back dmex")
	check(users.size() == 1, "still one account")

	# --- phone A, named while offline, goes online later: the account comes back, no second one (first review O2)
	reinstall("phone-A-android-id")
	App.profile_name = "newname"
	check(await Net.ensure_account("newname") == "ok" and Net._load_account().u == "dmex", "going online later brings back dmex")
	check(App.profile_name == "dmex" and users.size() == 1, "the profile takes dmex's name and no account is made")

	# --- the recovery link cannot be reached: nothing is made (first review O5)
	reinstall("phone-A-android-id")
	ask_down = true
	check(await Net.register_profile("othername") == "fail", "no answer from the server: fail")
	check(not Net.has_account() and users.size() == 1, "and no second account is made")
	check(await Net.ensure_account("othername") == "fail" and users.size() == 1, "going online without an answer makes none either")
	ask_down = false

	# --- sign-in fails only for the network: the account is kept for later, not dropped (first review O5)
	reinstall("phone-A-android-id")
	net_down = true
	check(await Net.register_profile("othername") == "back" and Net._load_account().u == "dmex", "a network failure keeps the recovered account")
	net_down = false
	check(await Net.ensure_account("dmex") == "ok", "and it signs in later")

	# --- the profile screen's look finished first: Continue still says welcome back (first review O7)
	reinstall("phone-A-android-id")
	check(not (await Net.recover_account()).is_empty(), "the look brings dmex back")
	check(await Net.register_profile("typed") == "back" and Net.recovered_name == "dmex", "Continue after it: back, not a rename to what was typed")

	# --- phone B (a stranger, or the test app: another ID) types dmex: taken, nothing made, nothing deleted
	reinstall("phone-B-android-id")
	asks.clear()
	check(await Net.register_profile("dmex") == "taken", "another phone typing dmex is told it is taken")
	check(asks.any(func(m): return m.a == "free" and m.name == "dmex"), "it asked the server whether dmex was unused for 3 months")
	check(not Net.has_account() and users.size() == 1, "no account was made and dmex is untouched")
	check(await Net.register_profile("Dmex") == "taken", "any case of dmex is taken")

	# --- a name unused for 3 months: the server frees it and phone B gets it as a new account
	users["sleepy"] = {"u": "sleepy", "p": "old", "name": "sleepy"}
	dormant["sleepy"] = true
	check(await Net.register_profile("sleepy") == "ok", "a dormant name is freed and taken")
	check(users.sleepy.p != "old" and Net._load_account().u == "sleepy", "as a new account on phone B")

	# --- after a rename the new name is left again
	server({"t": "me", "tag": "sleepy", "name": "sleepy"})
	deliver()
	server({"t": "device", "ok": true})
	check(await Net.ensure_account("Sleepy Joe") == "ok", "phone B renames itself")
	server({"t": "me", "tag": "sleepy", "name": "Sleepy Joe"})
	var again := deliver()
	check(again.size() >= 1 and again.all(func(m): return m.a == "device" and Net._unseal(m.sealed).name == "Sleepy Joe"), "the new name is left for a reinstall")
	server({"t": "device", "ok": true})

	# --- a rename is left for a reinstall at once, not at the next start (second review F7)
	Net.outbox.clear()
	check(await Net.ensure_account("Sleepy Sam") == "ok", "phone B renames itself again")
	var now_sent := deliver()
	check(now_sent.size() == 1 and now_sent[0].a == "device" and Net._unseal(now_sent[0].sealed).name == "Sleepy Sam", "the new name is sent right after the rename")

	# --- "Delete online account" tells the server to drop this phone's copy (second review F8)
	Net.outbox.clear()
	check(await Net.delete_account(), "phone B deletes its account")
	check(deliver().any(func(m): return m.a == "forget"), "and the server is told to forget this phone")
	check(not users.has("sleepy") and not Net.has_account(), "the account is gone")

	# --- an account deleted with "Delete online account" does not come back
	reinstall("phone-A-android-id")
	users.erase("dmex")
	check((await Net.recover_account()).is_empty() and not Net.has_account(), "a deleted account is not left on the phone by the profile screen's look")
	reinstall("phone-A-android-id")
	check(await Net.register_profile("dmex") == "ok" and Net.recovered_name == "", "a deleted account is not brought back: dmex is made again")
	check(Net._load_account().u == "dmex" and Net._load_account().p != Net._unseal(sealed).p, "as a new account")

	# --- offline: nothing is asked
	reinstall("phone-A-android-id")
	App.OFFLINE = true
	asks.clear()
	check((await Net.recover_account()).is_empty() and asks.is_empty(), "offline: no recovery asked")
	App.OFFLINE = false

	Net.cognito_hook = null
	Net.ask_hook = null
	Net.outbox = null
	print("ACCOUNT_RECOVER " + ("PASS" if fails == 0 else "FAILED %d" % fails))
	get_tree().quit(0 if fails == 0 else 1)
