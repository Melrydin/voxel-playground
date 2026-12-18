@tool
extends EditorExportPlugin


func _get_name() -> String:
	return "VoxelPlaygroundAssets"


func _export_begin(_features: PackedStringArray, _debug: bool, _path: String, _flags: int) -> void:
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
