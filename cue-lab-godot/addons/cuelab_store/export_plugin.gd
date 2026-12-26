@tool
extends EditorPlugin
## Adds the CueLabStore Android plugin (bin/cuelab-store-release.aar, built from android-plugin/) to Gradle exports,
## with the same Billing / AdMob / consent library versions as the Play Store app, and the AdMob app ID.
## Usage statistics (CueLabMetrics): Firebase Analytics and the Play Install Referrer are always packaged, collection
## off in the manifest. A build talks to Firebase only when firebase.local.cfg (repository root, git-ignored, outside
## res:// so never packed) has a section named after this export's package, written into the manifest here. The store
## package gets the production app; any other package only its own (a QA app), never the production one.

var _export: AndroidExport

func _enter_tree() -> void:
	_export = AndroidExport.new()
	add_export_plugin(_export)

func _exit_tree() -> void:
	remove_export_plugin(_export)
	_export = null

class AndroidExport extends EditorExportPlugin:
	## Google's public test app ID for test builds; Cue Lab's real one only for the Play package (store builds).
	const TEST_APP_ID := "ca-app-pub-3940256099942544~3347511713"
	const REAL_APP_ID := "ca-app-pub-2818382823189788~3922353464"
	const STORE_PACKAGE := "com.holadmex.cuelab"

	func _supports_platform(platform: EditorExportPlatform) -> bool:
		return platform is EditorExportPlatformAndroid

	func _get_android_libraries(platform: EditorExportPlatform, debug: bool) -> PackedStringArray:
		return PackedStringArray(["res://addons/cuelab_store/bin/cuelab-store-release.aar"])

	func _get_android_dependencies(platform: EditorExportPlatform, debug: bool) -> PackedStringArray:
		return PackedStringArray([
			"com.android.billingclient:billing:8.3.0",
			"com.google.android.gms:play-services-ads:25.5.0",
			"com.google.android.ump:user-messaging-platform:4.0.0",
			"com.google.firebase:firebase-analytics:24.0.0",   # Firebase BOM 35.3.0's version
			"com.android.installreferrer:installreferrer:2.2",
		])

	const MetricsConfig := preload("res://addons/cuelab_store/metrics_config.gd")

	## Before Gradle runs: this package's Firebase string resources (google_app_id …), or none (metrics_config.gd).
	func _export_begin(features: PackedStringArray, is_debug: bool, _path: String, _flags: int) -> void:
		if features.has("android"):
			MetricsConfig.write_resources(str(get_option("package/unique_name")), is_debug)

	func _get_android_manifest_application_element_contents(platform: EditorExportPlatform, debug: bool) -> String:
		var package := str(get_option("package/unique_name"))
		var store: bool = not debug and package == STORE_PACKAGE
		return '<meta-data android:name="com.google.android.gms.ads.APPLICATION_ID" android:value="%s"/>\n' % (REAL_APP_ID if store else TEST_APP_ID) \
			+ MetricsConfig.export_lines(package, debug)

	func _get_name() -> String:
		return "CueLabStore"
