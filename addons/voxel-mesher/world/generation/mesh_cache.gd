@tool
class_name MeshCache
extends RefCounted
## Finished meshes on disk by name, one folder per cache key under a root, so a restart
## skips the build. The manifest is written last and only after every chunk saved, so a
## half-written folder is never "complete". Only the newest key per root is kept: a world
## key is ~1 GB.

const DEFAULT_ROOT := "user://voxel_cache"
const MANIFEST := "manifest.txt"
## Roots of earlier cache layouts, never read any more. Only these may be deleted by name;
## DEFAULT_ROOT is the terrain cache of worlds that do not stream and must not be listed.
const OBSOLETE_ROOTS: Array[String] = [
	"user://voxel_cache_overworld",
	"user://voxel_cache_assets",
	"user://voxel_cache_assets_lod",
	"user://voxel_cache_agents",
	"user://voxel_cache_agents_lod",
]

var _root: String
var _folder: String


func _init(cache_key: String, cache_root: String = "") -> void:
	_root = cache_root if not cache_root.is_empty() else DEFAULT_ROOT
	_folder = _root.path_join(cache_key)


static func clear_all(cache_root: String = "") -> void:
	var folder_root := cache_root if not cache_root.is_empty() else DEFAULT_ROOT
	if not DirAccess.dir_exists_absolute(folder_root):
		return
	for folder in DirAccess.get_directories_at(folder_root):
		_remove_folder(folder_root.path_join(folder))


static func remove_obsolete_roots(roots: Array[String] = OBSOLETE_ROOTS) -> void:
	for obsolete_root in roots:
		if not DirAccess.dir_exists_absolute(obsolete_root):
			continue
		clear_all(obsolete_root)
		DirAccess.remove_absolute(obsolete_root)
		VoxelLog.info("removed obsolete cache %s" % obsolete_root, "Cache")


## Sources in the editor; an export holds compiled .gdc files in their place.
static func collect_scripts(folder: String) -> PackedStringArray:
	var scripts := PackedStringArray()
	for file in DirAccess.get_files_at(folder):
		if file.ends_with(".gd") or file.ends_with(".gdc"):
			scripts.append(folder.path_join(file))
	for child in DirAccess.get_directories_at(folder):
		scripts.append_array(collect_scripts(folder.path_join(child)))
	return scripts


## Hash of the scripts as they lie on disk, read anew so a regenerate after an edit sees it.
static func digest_scripts(paths: PackedStringArray) -> String:
	var hashing := HashingContext.new()
	hashing.start(HashingContext.HASH_MD5)
	for path in paths:
		hashing.update(path.to_utf8_buffer())
		var bytes := FileAccess.get_file_as_bytes(path)
		if not bytes.is_empty():
			hashing.update(bytes)
	return hashing.finish().hex_encode()


func has_all() -> bool:
	return FileAccess.file_exists(_folder.path_join(MANIFEST))


## Returns an empty dictionary when any listed chunk is missing: a partial load would show
## holes until the cache is cleared by hand, an empty one makes the caller rebuild.
func load_all() -> Dictionary[String, ArrayMesh]:
	var meshes: Dictionary[String, ArrayMesh] = {}
	for line in FileAccess.get_file_as_string(_folder.path_join(MANIFEST)).split("\n", false):
		var path := _folder.path_join(line + ".res")
		var mesh := load(path) as ArrayMesh if ResourceLoader.exists(path) else null
		if mesh == null:
			VoxelLog.warn("cache incomplete, rebuilding: %s" % path, "Cache")
			return {} as Dictionary[String, ArrayMesh]
		meshes[line] = mesh
	return meshes


func save_all(meshes: Dictionary[String, ArrayMesh]) -> void:
	if meshes.is_empty():
		VoxelLog.warn("not caching an empty world", "Cache")
		return
	DirAccess.make_dir_recursive_absolute(_folder)
	var names := PackedStringArray()
	for file_name in meshes:
		var error := ResourceSaver.save(meshes[file_name], _folder.path_join(file_name + ".res"))
		if error != OK:
			VoxelLog.error("cache write failed (%s), not caching" % error_string(error), "Cache")
			return
		names.append(file_name)
	if _write_manifest(names):
		_remove_other_folders()


func _write_manifest(names: PackedStringArray) -> bool:
	var manifest := FileAccess.open(_folder.path_join(MANIFEST), FileAccess.WRITE)
	if manifest == null:
		VoxelLog.error(
			"cache manifest not writable: %s" % error_string(FileAccess.get_open_error()), "Cache"
		)
		return false
	manifest.store_string("\n".join(names))
	manifest.close()
	return true


func _remove_other_folders() -> void:
	for folder in DirAccess.get_directories_at(_root):
		var path := _root.path_join(folder)
		if path != _folder:
			_remove_folder(path)


static func _remove_folder(path: String) -> void:
	for child in DirAccess.get_directories_at(path):
		_remove_folder(path.path_join(child))
	for file in DirAccess.get_files_at(path):
		DirAccess.remove_absolute(path.path_join(file))
	DirAccess.remove_absolute(path)


static func chunk_name(key: Vector3i) -> String:
	return "chunk_%d_%d_%d" % [key.x, key.y, key.z]


static func key_from_name(file_name: String) -> Vector3i:
	var parts := file_name.split("_")
	return Vector3i(int(parts[1]), int(parts[2]), int(parts[3]))
