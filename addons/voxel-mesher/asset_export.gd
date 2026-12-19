@tool
extends EditorExportPlugin


func _get_name() -> String:
	return "VoxelMesherAssets"


func _export_begin(features: PackedStringArray, debug: bool, _path: String, _flags: int) -> void:
	if features.has("linux") and features.has("x86_64"):
		var descriptor := NativeExtension.DESCRIPTOR
		add_file(descriptor, FileAccess.get_file_as_bytes(descriptor), false)
		var mode := "debug" if debug else "release"
		add_shared_object(NativeExtension.LIBRARY % mode, PackedStringArray(), "")
	_add_assets("res://")


func _add_assets(folder: String) -> void:
	var directory := DirAccess.open(folder)
	if directory == null or directory.file_exists(".gdignore"):
		return
	for filename in directory.get_files():
		if filename.get_extension() == "vxa":
			var path := folder.path_join(filename)
			add_file(path, FileAccess.get_file_as_bytes(path), false)
	for child in directory.get_directories():
		if not child.begins_with(".") and not directory.is_link(child):
			_add_assets(folder.path_join(child))
