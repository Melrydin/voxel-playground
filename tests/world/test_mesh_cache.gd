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
