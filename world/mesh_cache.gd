@tool
class_name MeshCache
extends RefCounted
## Finished chunk meshes on disk, one folder per DioramaParams.cache_key(), so a restart
## skips the build. The manifest is written last: a half-written folder is never "complete".

const DEFAULT_ROOT := "user://voxel_cache"
const MANIFEST := "manifest.txt"

## Tests point this elsewhere so they never wipe the real cache.
static var root: String = DEFAULT_ROOT

var _folder: String


func _init(cache_key: String) -> void:
	_folder = root.path_join(cache_key)


static func clear_all() -> void:
	if not DirAccess.dir_exists_absolute(root):
		return
	for folder in DirAccess.get_directories_at(root):
		var path := root.path_join(folder)
		for file in DirAccess.get_files_at(path):
			DirAccess.remove_absolute(path.path_join(file))
		DirAccess.remove_absolute(path)


func has_all() -> bool:
	return FileAccess.file_exists(_folder.path_join(MANIFEST))


func load_all() -> Dictionary[Vector3i, ArrayMesh]:
	var meshes: Dictionary[Vector3i, ArrayMesh] = {}
	for line in FileAccess.get_file_as_string(_folder.path_join(MANIFEST)).split("\n", false):
		var mesh := load(_folder.path_join(line + ".res")) as ArrayMesh
		if mesh != null:
			meshes[_key_from_name(line)] = mesh
	return meshes


func save_all(meshes: Dictionary[Vector3i, ArrayMesh]) -> void:
	if meshes.is_empty():
		Log.warn("not caching an empty diorama", "Cache")
		return
	DirAccess.make_dir_recursive_absolute(_folder)
	var names := PackedStringArray()
	for key in meshes:
		var file_name := chunk_name(key)
		ResourceSaver.save(meshes[key], _folder.path_join(file_name + ".res"))
		names.append(file_name)
	var manifest := FileAccess.open(_folder.path_join(MANIFEST), FileAccess.WRITE)
	manifest.store_string("\n".join(names))


static func chunk_name(key: Vector3i) -> String:
	return "chunk_%d_%d_%d" % [key.x, key.y, key.z]


static func _key_from_name(file_name: String) -> Vector3i:
	var parts := file_name.split("_")
	return Vector3i(int(parts[1]), int(parts[2]), int(parts[3]))
