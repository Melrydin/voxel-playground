extends GutTest
## An empty build (e.g. scripts not running in the editor) once got cached as a valid
## result, and every later start showed an empty world.


func before_all() -> void:
	MeshCache.root = "user://voxel_cache_test"


func after_all() -> void:
	MeshCache.clear_all()
	MeshCache.remove_obsolete_roots(["user://test_obsolete_a", "user://test_keep"])
	MeshCache.root = MeshCache.DEFAULT_ROOT


func after_each() -> void:
	MeshCache.clear_all()


func test_empty_result_is_not_cached() -> void:
	var cache := MeshCache.new("empty_test")
	var nothing: Dictionary[String, ArrayMesh] = {}
	cache.save_all(nothing)
	assert_false(cache.has_all())


func test_saved_meshes_load_back() -> void:
	var cache := MeshCache.new("roundtrip_test")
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


func _triangle() -> Array:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3.ZERO, Vector3.UP, Vector3.RIGHT])
	return arrays


func test_root_can_be_redirected() -> void:
	assert_eq(MeshCache.root, "user://voxel_cache_test", "tests must never touch the real cache")


## Each key is about 1 GB; old keys piled up to 7 GB within minutes.
func test_saving_removes_older_cache_folders() -> void:
	var old := MeshCache.new("old_key")
	old.save_all(_one_mesh())
	var current := MeshCache.new("new_key")
	current.save_all(_one_mesh())
	assert_false(DirAccess.dir_exists_absolute(MeshCache.root.path_join("old_key")))
	assert_true(current.has_all())


func test_missing_chunk_file_is_a_cache_miss() -> void:
	var cache := MeshCache.new("broken_key")
	var meshes := _one_mesh()
	meshes["chunk_1_1_1"] = meshes["chunk_-1_2_3"]
	cache.save_all(meshes)
	DirAccess.remove_absolute(MeshCache.root.path_join("broken_key").path_join("chunk_1_1_1.res"))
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
	MeshCache.new("world_key").save_all(_one_mesh())
	assert_true(assets.has_all())
	assert_eq(assets.load_all().size(), 1)
	MeshCache.clear_all(other_root)


func test_name_and_key_convert_both_ways() -> void:
	assert_eq(MeshCache.key_from_name(MeshCache.chunk_name(Vector3i(-4, 0, 7))), Vector3i(-4, 0, 7))
