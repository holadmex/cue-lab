extends Node
## Usage statistics in an Android export (addons/cuelab_store/metrics_config.gd, tracking brief §2): Firebase stays off
## in the manifest, a build talks to Firebase only with its own section of firebase.local.cfg, the production app is
## never written into a test or debug build, and nothing in the file can break the manifest XML.
const MC := preload("res://addons/cuelab_store/metrics_config.gd")
var fails := 0

func check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok:
		fails += 1

func _ready() -> void:
	var dir := OS.get_user_data_dir()
	var cfg := dir.path_join("firebase.local.cfg")
	var none := dir.path_join("no-such-file.cfg")
	var f := FileAccess.open(cfg, FileAccess.WRITE)
	f.store_string('[com.holadmex.cuelab]\napp_id="1:111111111111:android:aaaaaaaaaaaaaaaa"\napi_key="AIzaSyTESTONLY-not-a-real-key_0000000"\nproject_id="cue-lab-test"\nsender_id="111111111111"\n\n' +
		'[com.cuelab.godottest]\napp_id="1:222222222222:android:bbbbbbbbbbbbbbbb"\napi_key="AIzaSyQAONLY-not-a-real-key_00000000"\nproject_id="cue-lab-qa"\n\n' +
		'[com.cuelab.badxml]\napp_id="1:3:android:c\\"/><evil x=\\""\napi_key="k"\nproject_id="p"\n\n' +
		'[com.cuelab.halfdone]\napp_id="1:4:android:d"\nproject_id="p"\n')
	f.close()
	var off := MC.export_lines("com.holadmex.cuelab", false, none)
	check(off.contains('firebase_analytics_collection_enabled" android:value="false"'), "collection is off in every manifest")
	for k in ["analytics_storage", "ad_storage", "ad_user_data", "ad_personalization_signals"]:
		check(off.contains('google_analytics_default_allow_%s" android:value="false"' % k), "consent default denied: " + k)
	check(off.contains('google_analytics_adid_collection_enabled" android:value="false"'), "no advertising ID from Analytics")
	check(not off.contains("cuelab.firebase."), "no firebase.local.cfg: no Firebase app (every call a no-op)")
	var prod := MC.export_lines("com.holadmex.cuelab", false, cfg)
	check(prod.contains("1:111111111111:android:aaaaaaaaaaaaaaaa") and prod.contains('build_kind" android:value="prod"'), "the Play package's release export: the production app")
	var dbg := MC.export_lines("com.holadmex.cuelab", true, cfg)
	check(not dbg.contains("cuelab.firebase."), "a debug export of the Play package: no Firebase app (it would count as production)")
	var qa := MC.export_lines("com.cuelab.godottest", false, cfg)
	check(qa.contains("1:222222222222:android:bbbbbbbbbbbbbbbb") and qa.contains('build_kind" android:value="qa"') and not qa.contains("111111111111"), "the test build: only its own QA app, never the production one")
	check(not MC.export_lines("com.cuelab.godotlocal", false, cfg).contains("cuelab.firebase."), "a package with no section (Android local): no Firebase app")
	check(not MC.export_lines("com.cuelab.badxml", false, cfg).contains("cuelab.firebase.") and not MC.export_lines("com.cuelab.badxml", false, cfg).contains("evil"), "a value that would break the manifest XML: refused whole")
	check(not MC.export_lines("com.cuelab.halfdone", false, cfg).contains("cuelab.firebase."), "a section missing its api key: no Firebase app")
	# Firebase Analytics reads google_app_id only from string resources (review O65-1): the export writes them
	var vx := MC.values_xml("com.cuelab.godottest", false, cfg)
	check(vx.contains('<string name="google_app_id" translatable="false">1:222222222222:android:bbbbbbbbbbbbbbbb</string>') and vx.contains('name="google_api_key"') and vx.contains('name="project_id"') and not vx.contains("111111111111"), "the test build gets its QA app as string resources (google_app_id …)")
	check(MC.values_xml("com.holadmex.cuelab", false, cfg).contains("1:111111111111:android:aaaaaaaaaaaaaaaa") and MC.values_xml("com.holadmex.cuelab", false, cfg).contains('name="gcm_defaultSenderId"'), "the Play release export: the production app's resources")
	check(MC.values_xml("com.holadmex.cuelab", true, cfg) == "" and MC.values_xml("com.cuelab.godotlocal", false, cfg) == "" and MC.values_xml("com.cuelab.badxml", false, cfg) == "", "debug Play export, no section, or a bad value: no resources")
	var rf := "user://res/values/cuelab_firebase.xml"
	check(MC.write_resources("com.cuelab.godottest", false, cfg, rf) != "" and FileAccess.get_file_as_string(rf).contains("google_app_id"), "a configured export writes the values file")
	check(MC.write_resources("com.cuelab.godotlocal", false, cfg, rf) == "" and not FileAccess.file_exists(rf), "the next export without configuration removes it (no app id left from an earlier build)")
	var ep := FileAccess.get_file_as_string("res://addons/cuelab_store/export_plugin.gd")
	check(ep.contains("func _export_begin(") and ep.contains("MetricsConfig.write_resources("), "the export plugin writes the resources before Gradle runs")
	DirAccess.remove_absolute(cfg)
	print("metrics_config: %s" % ("PASS" if fails == 0 else "%d FAILED" % fails))
	get_tree().quit(1 if fails else 0)
