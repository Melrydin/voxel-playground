extends GutTest
## An empty build (e.g. scripts not running in the editor) once got cached as a valid
## result, and every later start showed an empty world.


func before_all() -> void:
	MeshCache.root = "user://voxel_cache_test"


func after_all() -> void:
	MeshCache.clear_all()
	MeshCache.root = MeshCache.DEFAULT_ROOT


func after_each() -> void:
	MeshCache.clear_all()


func test_empty_result_is_not_cached() -> void:
	var cache := MeshCache.new("empty_test")
	var nothing: Dictionary[Vector3i, ArrayMesh] = {}
	cache.save_all(nothing)
	assert_false(cache.has_all())


func test_saved_meshes_load_back() -> void:
	var cache := MeshCache.new("roundtrip_test")
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, _triangle())
	var meshes: Dictionary[Vector3i, ArrayMesh] = {Vector3i(-1, 2, 3): mesh}
	cache.save_all(meshes)
	assert_true(cache.has_all())
	assert_eq(cache.load_all().keys(), [Vector3i(-1, 2, 3)])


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
	meshes[Vector3i(1, 1, 1)] = meshes[Vector3i(-1, 2, 3)]
	cache.save_all(meshes)
	DirAccess.remove_absolute(MeshCache.root.path_join("broken_key").path_join("chunk_1_1_1.res"))
	assert_true(cache.load_all().is_empty())


func _one_mesh() -> Dictionary[Vector3i, ArrayMesh]:
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, _triangle())
	var meshes: Dictionary[Vector3i, ArrayMesh] = {Vector3i(-1, 2, 3): mesh}
	return meshes
