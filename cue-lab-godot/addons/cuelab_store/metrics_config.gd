extends RefCounted
## Usage statistics in an Android export (export_plugin.gd): the manifest lines that keep Firebase Analytics off until
## the app decides, and this package's Firebase app from firebase.local.cfg (repository root, git-ignored, outside
## res:// so never packed). A plain script so tests can check it (tests/metrics_config.gd); the editor plugin calls it.
##
## firebase.local.cfg, one section per Android package (values from the Firebase console's Android app):
##   [com.holadmex.cuelab]          the Play Store app (production)
##   app_id="1:000000000000:android:0000000000000000"
##   api_key="..."
##   project_id="..."
##   sender_id="000000000000"
##   [com.cuelab.godottest]         a separate QA app for the phone test build (DebugView), never the production one

const FIREBASE_KEYS := ["app_id", "api_key", "project_id", "sender_id"]

## This package's Firebase app from firebase.local.cfg, or {} (no file, no section, or a field missing).
static func firebase_config(package: String, path := "") -> Dictionary:
	if path == "":
		path = ProjectSettings.globalize_path("res://").path_join("../firebase.local.cfg").simplify_path()
	var c := ConfigFile.new()
	if c.load(path) != OK or not c.has_section(package):
		return {}
	var out := {}
	for k in FIREBASE_KEYS:
		var v := str(c.get_value(package, k, "")).strip_edges()
		if v == "" and k != "sender_id":
			return {}
		if v != "" and not _safe_value(v):
			return {}   # only the characters of Firebase ids and keys: nothing that could break the manifest XML
		out[k] = v
	return out

static func _safe_value(v: String) -> bool:
	for ch in v:
		if not ((ch >= "a" and ch <= "z") or (ch >= "A" and ch <= "Z") or (ch >= "0" and ch <= "9") or ch in ":-_."):
			return false
	return v.length() <= 120

## The manifest lines for usage statistics: collection and every consent type off until the app decides
## (CueLabMetrics.applyConsent), no advertising ID or ad personalisation from Analytics, and this package's
## Firebase app when configured.
static func manifest(package: String, store: bool, path := "") -> String:
	var m := ""
	for kv in [["firebase_analytics_collection_enabled", "false"], ["google_analytics_adid_collection_enabled", "false"],
			["google_analytics_default_allow_analytics_storage", "false"], ["google_analytics_default_allow_ad_storage", "false"],
			["google_analytics_default_allow_ad_user_data", "false"], ["google_analytics_default_allow_ad_personalization_signals", "false"]]:
		m += '<meta-data android:name="%s" android:value="%s"/>\n' % kv
	var fc := firebase_config(package, path)
	if not fc.is_empty():
		for k in FIREBASE_KEYS:
			if str(fc.get(k, "")) != "":
				m += '<meta-data android:name="cuelab.firebase.%s" android:value="%s"/>\n' % [k, fc[k]]
		m += '<meta-data android:name="cuelab.firebase.build_kind" android:value="%s"/>\n' % ("prod" if store else "qa")
	return m

const STORE_PACKAGE := "com.holadmex.cuelab"

## Firebase Analytics reads its app id only from the string resource google_app_id (FirebaseOptions passed to
## FirebaseApp.initializeApp are never seen by measurement), so a configured export also writes the resources that
## google-services.json would generate into the Gradle build's res/values; an unconfigured one removes them.
const RES_FILE := "res://android/build/res/values/cuelab_firebase.xml"
const RES_NAMES := {"app_id": "google_app_id", "api_key": "google_api_key", "project_id": "project_id", "sender_id": "gcm_defaultSenderId"}

## The values file for one export ("" when this export gets no Firebase app: same rule as export_lines).
static func values_xml(package: String, debug: bool, path := "") -> String:
	var store: bool = not debug and package == STORE_PACKAGE
	if package == STORE_PACKAGE and not store:
		return ""
	var fc := firebase_config(package, path)
	if fc.is_empty():
		return ""
	var x := '<?xml version="1.0" encoding="utf-8"?>\n<!-- written at export by addons/cuelab_store (firebase.local.cfg); not committed -->\n<resources>\n'
	for k in FIREBASE_KEYS:
		if str(fc.get(k, "")) != "":
			x += '    <string name="%s" translatable="false">%s</string>\n' % [RES_NAMES[k], fc[k]]
	return x + "</resources>\n"

## Writes (or removes) the values file for this export. Returns the text written ("" when removed).
static func write_resources(package: String, debug: bool, path := "", res_file := RES_FILE) -> String:
	var x := values_xml(package, debug, path)
	var abs := ProjectSettings.globalize_path(res_file)
	if x == "":
		if FileAccess.file_exists(res_file):
			DirAccess.remove_absolute(abs)
		return ""
	DirAccess.make_dir_recursive_absolute(abs.get_base_dir())
	var f := FileAccess.open(res_file, FileAccess.WRITE)
	if f == null:
		push_error("Firebase resources not written: %s" % abs)
		return ""
	f.store_string(x)
	f.close()
	return x

## The lines for one export: the Play package's release export gets the production app; a debug export of it gets
## none (it would count as production); any other package only its own section (a QA app).
static func export_lines(package: String, debug: bool, path := "") -> String:
	var store: bool = not debug and package == STORE_PACKAGE
	return manifest(package if (store or package != STORE_PACKAGE) else "-", store, path)
