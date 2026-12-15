extends GutTest
## Spec budget: a full rebuild without cache stays under 30 s.

const ASSET_CACHE := "user://voxel_cache_test_assets_time"


func before_all() -> void:
	MeshCache.obsolete_roots = []


func after_all() -> void:
	MeshCache.clear_all(ASSET_CACHE)
	MeshCache.clear_all(ASSET_CACHE + AssetLibrary.LOD_CACHE_SUFFIX)
	MeshCache.obsolete_roots = MeshCache.OBSOLETE_ROOTS.duplicate()


func test_full_generation_under_budget() -> void:
	var generator := WorldGenerator.new()
	generator.params = DioramaParams.new()
	generator.use_cache = false
	generator.asset_cache_root = ASSET_CACHE
	watch_signals(generator)
	add_child_autofree(generator)
	var stats: Dictionary = get_signal_parameters(generator, "generated")[0]
	Log.info("full generation: %s" % stats, "Perf")
	assert_lt(stats.seconds, 30.0)
