@tool
extends EditorPlugin
## Adds the 29 Cards Android plugins (Godot v2 plugins) to Android exports.
## The AARs are built by tools/build_android_plugins.ps1 into ./bin/.

const PLUGINS: PackedStringArray = ["WifiDirect", "LocalHotspot", "NearbyConnections"]

var _export_plugin: Card29AndroidExportPlugin

func _enter_tree() -> void:
	_export_plugin = Card29AndroidExportPlugin.new()
	add_export_plugin(_export_plugin)

func _exit_tree() -> void:
	remove_export_plugin(_export_plugin)
	_export_plugin = null


class Card29AndroidExportPlugin extends EditorExportPlugin:
	func _get_name() -> String:
		return "Card29AndroidPlugins"

	func _supports_platform(platform: EditorExportPlatform) -> bool:
		return platform is EditorExportPlatformAndroid

	func _get_android_libraries(_platform: EditorExportPlatform, _debug: bool) -> PackedStringArray:
		var libs := PackedStringArray()
		for plugin_name in PLUGINS:
			var rel := "card29_android_plugins/bin/%s.aar" % plugin_name
			if FileAccess.file_exists("res://addons/" + rel):
				libs.append(rel)
			else:
				push_warning("29 Cards: %s Android plugin not built (run tools/build_android_plugins.ps1)." % plugin_name)
		return libs

	func _get_android_dependencies(_platform: EditorExportPlatform, _debug: bool) -> PackedStringArray:
		return PackedStringArray(["com.google.android.gms:play-services-nearby:19.3.0"])
