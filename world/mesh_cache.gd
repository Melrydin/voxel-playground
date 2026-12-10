@tool
class_name MeshCache
extends RefCounted
## Finished chunk meshes on disk, one folder per DioramaParams.cache_key(), so a restart
## skips the build. The manifest is written last and only after every chunk saved, so a
## half-written folder is never "complete". Only the newest key is kept: each is ~1 GB.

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
		_remove_folder(root.path_join(folder))


func has_all() -> bool:
	return FileAccess.file_exists(_folder.path_join(MANIFEST))


## Returns an empty dictionary when any listed chunk is missing: a partial load would show
## holes until the cache is cleared by hand, an empty one makes the caller rebuild.
func load_all() -> Dictionary[Vector3i, ArrayMesh]:
	var meshes: Dictionary[Vector3i, ArrayMesh] = {}
	for line in FileAccess.get_file_as_string(_folder.path_join(MANIFEST)).split("\n", false):
		var path := _folder.path_join(line + ".res")
		var mesh := load(path) as ArrayMesh if ResourceLoader.exists(path) else null
		if mesh == null:
			Log.warn("cache incomplete, rebuilding: %s" % path, "Cache")
			return {} as Dictionary[Vector3i, ArrayMesh]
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
		var error := ResourceSaver.save(meshes[key], _folder.path_join(file_name + ".res"))
		if error != OK:
			Log.error("cache write failed (%s), not caching" % error_string(error), "Cache")
			return
		names.append(file_name)
	if _write_manifest(names):
		_remove_other_folders()


func _write_manifest(names: PackedStringArray) -> bool:
	var manifest := FileAccess.open(_folder.path_join(MANIFEST), FileAccess.WRITE)
	if manifest == null:
		Log.error(
			"cache manifest not writable: %s" % error_string(FileAccess.get_open_error()), "Cache"
		)
		return false
	manifest.store_string("\n".join(names))
	manifest.close()
	return true


func _remove_other_folders() -> void:
	for folder in DirAccess.get_directories_at(root):
		var path := root.path_join(folder)
		if path != _folder:
			_remove_folder(path)


static func _remove_folder(path: String) -> void:
	for file in DirAccess.get_files_at(path):
		DirAccess.remove_absolute(path.path_join(file))
	DirAccess.remove_absolute(path)


static func chunk_name(key: Vector3i) -> String:
	return "chunk_%d_%d_%d" % [key.x, key.y, key.z]


static func _key_from_name(file_name: String) -> Vector3i:
	var parts := file_name.split("_")
	return Vector3i(int(parts[1]), int(parts[2]), int(parts[3]))
