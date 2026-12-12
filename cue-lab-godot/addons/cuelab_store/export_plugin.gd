@tool
extends EditorPlugin
## Adds the CueLabStore Android plugin (bin/cuelab-store-release.aar, built from android-plugin/) to Gradle exports,
## with the same Billing / AdMob / consent library versions as the Play Store app, and the AdMob app ID.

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
		])

	func _get_android_manifest_application_element_contents(platform: EditorExportPlatform, debug: bool) -> String:
		var store: bool = not debug and str(get_option("package/unique_name")) == STORE_PACKAGE
		return '<meta-data android:name="com.google.android.gms.ads.APPLICATION_ID" android:value="%s"/>\n' % (REAL_APP_ID if store else TEST_APP_ID)

	func _get_name() -> String:
		return "CueLabStore"
