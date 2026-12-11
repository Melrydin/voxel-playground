extends GutTest


func before_all() -> void:
	MeshCache.root = "user://voxel_cache_test"


func after_all() -> void:
	MeshCache.clear_all()
	MeshCache.root = MeshCache.DEFAULT_ROOT


func _small() -> DioramaParams:
	var params := DioramaParams.new()
	params.island_size = 700
	params.pine_count = 2
	params.deciduous_count = 2
	params.bush_count = 2
	return params


func _generator(params: DioramaParams, use_cache: bool) -> DioramaGenerator:
	var generator := DioramaGenerator.new()
	generator.params = params
	generator.use_cache = use_cache
	return generator


func test_generate_creates_chunks_and_lights() -> void:
	var generator := _generator(_small(), false)
	add_child_autofree(generator)
	assert_gt(generator.get_node("Chunks").get_child_count(), 10)
	assert_eq(generator.get_node("Lights").get_child_count(), 2)


## The editor button calls regenerate() on a live node; old chunks must not pile up.
func test_regenerate_does_not_duplicate_children() -> void:
	var generator := _generator(_small(), false)
	add_child_autofree(generator)
	var chunk_count := generator.get_node("Chunks").get_child_count()
	generator.regenerate()
	assert_eq(generator.get_node("Chunks").get_child_count(), chunk_count)
	assert_eq(generator.get_node("Lights").get_child_count(), 2)


func test_chunk_positions_scale_with_voxel_size() -> void:
	var generator := _generator(_small(), false)
	add_child_autofree(generator)
	var chunk: MeshInstance3D = generator.get_node("Chunks").get_child(0)
	var parts := chunk.name.split("_")
	var key := Vector3(int(parts[1]), int(parts[2]), int(parts[3]))
	assert_almost_eq(chunk.position, key * 32 * 0.05, Vector3.ONE * 0.0001)


func test_cache_roundtrip() -> void:
	MeshCache.clear_all()
	var params := _small()
	var first := _generator(params, true)
	watch_signals(first)
	add_child_autofree(first)
	assert_false(get_signal_parameters(first, "generated")[0].from_cache)
	var second := _generator(params, true)
	watch_signals(second)
	add_child_autofree(second)
	var stats: Dictionary = get_signal_parameters(second, "generated")[0]
	assert_true(stats.from_cache)
	assert_eq(
		second.get_node("Chunks").get_child_count(), first.get_node("Chunks").get_child_count()
	)
	assert_eq(
		second.get_node("Lights").get_child_count(),
		2,
		"lights come from layout, not from the cache"
	)
	MeshCache.clear_all()


func test_cache_ignored_after_param_change() -> void:
	MeshCache.clear_all()
	var params := _small()
	add_child_autofree(_generator(params, true))
	var changed := _small()
	changed.world_seed = 99
	var second := _generator(changed, true)
	watch_signals(second)
	add_child_autofree(second)
	assert_false(get_signal_parameters(second, "generated")[0].from_cache)
	MeshCache.clear_all()


## Editing a builder must invalidate cached meshes, not only changing parameters.
func test_cache_key_covers_builder_code() -> void:
	var params := _small()
	var key := DioramaGenerator.cache_key_for(params)
	assert_ne(key, params.cache_key())
	assert_string_starts_with(key, params.cache_key())
	assert_eq(key, DioramaGenerator.cache_key_for(params))
	assert_true(DioramaGenerator.code_sources().has("res://world/tree_shapes.gd"))


## Every script that can change a mesh must be in the key; a hand-kept list missed some.
func test_code_sources_cover_all_voxel_and_world_scripts() -> void:
	assert_has(DioramaGenerator.CODE_FOLDERS, "res://assets/recipes/hall")
	var sources := DioramaGenerator.code_sources()
	for folder in DioramaGenerator.CODE_FOLDERS:
		for file in DirAccess.get_files_at(folder):
			var path: String = folder.path_join(file)
			if file.ends_with(".gd") and file != "mesh_cache.gd":
				assert_has(sources, path)


## A cache folder with a chunk missing must rebuild, not show a hole forever.
func test_incomplete_cache_rebuilds() -> void:
	var params := _small()
	add_child_autofree(_generator(params, true))
	var folder := MeshCache.root.path_join(DioramaGenerator.cache_key_for(params))
	DirAccess.remove_absolute(folder.path_join(MeshCache.chunk_name(Vector3i.ZERO) + ".res"))
	var second := _generator(params, true)
	watch_signals(second)
	add_child_autofree(second)
	assert_false(get_signal_parameters(second, "generated")[0].from_cache)
