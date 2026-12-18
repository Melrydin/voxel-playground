extends GutTest
## An empty build (e.g. scripts not running in the editor) once got cached as a valid
## result, and every later start showed an empty world.

const CACHE_ROOT := "user://voxel_cache_test"


func after_all() -> void:
	MeshCache.remove_obsolete_roots(["user://test_obsolete_a", "user://test_keep"])


func after_each() -> void:
	MeshCache.clear_all(CACHE_ROOT)


func test_empty_result_is_not_cached() -> void:
	var cache := MeshCache.new("empty_test", CACHE_ROOT)
	var nothing: Dictionary[String, ArrayMesh] = {}
	cache.save_all(nothing)
	assert_false(cache.has_all())


func test_saved_meshes_load_back() -> void:
	var cache := MeshCache.new("roundtrip_test", CACHE_ROOT)
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, _triangle())
	var meshes: Dictionary[String, ArrayMesh] = {"chunk_-1_2_3": mesh}
	cache.save_all(meshes)
	assert_true(cache.has_all())
	assert_eq(cache.load_all().keys(), ["chunk_-1_2_3"])


## Deletion safety: only the listed roots may go, never a sibling.
func test_remove_obsolete_roots_deletes_listed_roots_only() -> void:
	for root_path in ["user://test_obsolete_a", "user://test_keep"]:
		DirAccess.make_dir_recursive_absolute(root_path.path_join("key"))
		FileAccess.open(root_path.path_join("key/x.res"), FileAccess.WRITE).close()
	MeshCache.remove_obsolete_roots(["user://test_obsolete_a"] as Array[String])
	assert_false(DirAccess.dir_exists_absolute("user://test_obsolete_a"))
	assert_true(FileAccess.file_exists("user://test_keep/key/x.res"))


func test_remove_obsolete_roots_ignores_missing() -> void:
	MeshCache.remove_obsolete_roots(["user://test_obsolete_missing"] as Array[String])
	assert_false(DirAccess.dir_exists_absolute("user://test_obsolete_missing"))


func test_obsolete_roots_cover_every_old_root() -> void:
	for old_root in [
		"user://voxel_cache_overworld",
		"user://voxel_cache_assets",
		"user://voxel_cache_assets_lod",
		"user://voxel_cache_agents",
		"user://voxel_cache_agents_lod",
	]:
		assert_has(MeshCache.OBSOLETE_ROOTS, old_root)
	assert_does_not_have(MeshCache.OBSOLETE_ROOTS, MeshCache.DEFAULT_ROOT)
	assert_does_not_have(
		MeshCache.OBSOLETE_ROOTS, MeshCache.DEFAULT_ROOT + OverworldParams.new().cache_suffix()
	)


func _triangle() -> Array:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3.ZERO, Vector3.UP, Vector3.RIGHT])
	return arrays


## Each key is about 1 GB; old keys piled up to 7 GB within minutes.
func test_saving_removes_older_cache_folders() -> void:
	var old := MeshCache.new("old_key", CACHE_ROOT)
	old.save_all(_one_mesh())
	var current := MeshCache.new("new_key", CACHE_ROOT)
	current.save_all(_one_mesh())
	assert_false(DirAccess.dir_exists_absolute(CACHE_ROOT.path_join("old_key")))
	assert_true(current.has_all())


func test_missing_chunk_file_is_a_cache_miss() -> void:
	var cache := MeshCache.new("broken_key", CACHE_ROOT)
	var meshes := _one_mesh()
	meshes["chunk_1_1_1"] = meshes["chunk_-1_2_3"]
	cache.save_all(meshes)
	DirAccess.remove_absolute(CACHE_ROOT.path_join("broken_key").path_join("chunk_1_1_1.res"))
	assert_true(cache.load_all().is_empty())


func _one_mesh() -> Dictionary[String, ArrayMesh]:
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, _triangle())
	var meshes: Dictionary[String, ArrayMesh] = {"chunk_-1_2_3": mesh}
	return meshes


## Asset meshes live in their own root; saving the world cache must not delete them.
func test_two_roots_do_not_remove_each_other() -> void:
	var other_root := "user://voxel_cache_test_other"
	var assets := MeshCache.new("asset_key", other_root)
	assets.save_all(_one_mesh())
	MeshCache.new("world_key", CACHE_ROOT).save_all(_one_mesh())
	assert_true(assets.has_all())
	assert_eq(assets.load_all().size(), 1)
	MeshCache.clear_all(other_root)


func test_name_and_key_convert_both_ways() -> void:
	assert_eq(MeshCache.key_from_name(MeshCache.chunk_name(Vector3i(-4, 0, 7))), Vector3i(-4, 0, 7))


## A whole-map overworld must still read its terrain cache after startup cleanup.
func test_cleanup_keeps_active_root() -> void:
	var prefix := "user://voxel_cache_cleanup_test"
	var obsolete := prefix + "_overworld"
	var sibling := prefix + "_keep"
	var assets := "user://cache_cleanup_test_empty_assets"
	DirAccess.make_dir_absolute(assets)
	for root_path in [obsolete, sibling]:
		DirAccess.make_dir_recursive_absolute(root_path.path_join("key"))
		FileAccess.open(root_path.path_join("key/x.res"), FileAccess.WRITE).close()

	var params := OverworldParams.new()
	params.streaming = false
	params.map_size = 128
	params.forest_band = 20
	params.river_width = 12
	params.river_meander = 6
	params.bush_count = 0

	for expected_hit: bool in [false, true]:
		var generator := WorldGenerator.new()
		generator.params = params
		generator.asset_folders = [assets]
		generator.terrain_cache_base = prefix
		generator.obsolete_cache_roots = [obsolete]
		add_child_autofree(generator)
		assert_eq(generator.last_stats.get("from_cache"), expected_hit)
	assert_false(DirAccess.dir_exists_absolute(obsolete))
	assert_true(FileAccess.file_exists(sibling.path_join("key/x.res")))
	MeshCache.remove_obsolete_roots([obsolete, prefix + "_overworld_full", sibling])
	DirAccess.remove_absolute(assets)


## An export holds compiled .gdc files and .gd.remap stubs instead of sources; a scan for .gd
## alone hashed nothing there and served stale terrain.
func test_collect_scripts_finds_compiled_scripts() -> void:
	var folder := "user://test_compiled_scripts"
	DirAccess.make_dir_recursive_absolute(folder)
	for file_name in ["terrain.gdc", "terrain.gd.remap"]:
		var file := FileAccess.open(folder.path_join(file_name), FileAccess.WRITE)
		file.store_string("x")
		file.close()
	assert_eq(
		MeshCache.collect_scripts(folder), PackedStringArray([folder.path_join("terrain.gdc")])
	)
	for file_name in ["terrain.gdc", "terrain.gd.remap"]:
		DirAccess.remove_absolute(folder.path_join(file_name))
	DirAccess.remove_absolute(folder)
