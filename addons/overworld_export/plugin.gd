@tool
extends EditorPlugin


class OverworldExport:
	extends EditorExportPlugin

	func _get_name() -> String:
		return "OverworldColumns"

	func _export_begin(
		features: PackedStringArray, debug: bool, _path: String, _flags: int
	) -> void:
		if not features.has("linux") or not features.has("x86_64"):
			return
		var descriptor := "res://demo/native/bin/overworld.gdextension.cfg"
		add_file(descriptor, FileAccess.get_file_as_bytes(descriptor), false)
		var mode := "debug" if debug else "release"
		var library := "res://demo/native/bin/liboverworld.linux.template_%s.x86_64.so" % mode
		add_shared_object(library, PackedStringArray(), "")


var _exporter := OverworldExport.new()


func _enter_tree() -> void:
	add_export_plugin(_exporter)


func _exit_tree() -> void:
	remove_export_plugin(_exporter)
