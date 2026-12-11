extends GutTest
## The generator must build any world a WorldParams describes, not only the diorama; the
## overworld plugs in through the same blueprint.


## A world that places nothing and lays a flat 64 × 64 slab.
class SlabBlueprint:
	extends WorldBlueprint

	func place_assets(_footprints: Dictionary[StringName, int]) -> Array[AssetPlacement]:
		return []

	func build_terrain(
		grid: VoxelGrid, palette: VoxelPalette, _placements: Array[AssetPlacement]
	) -> void:
		grid.fill_box(Vector3i.ZERO, Vector3i(63, 0, 63), palette.id_of(&"meadow_mid"))


class SlabParams:
	extends WorldParams

	func world_size() -> int:
		return 64

	func create_blueprint() -> WorldBlueprint:
		return SlabBlueprint.new()

	func cache_suffix() -> String:
		return "_slab"


func before_all() -> void:
	MeshCache.root = "user://voxel_cache_test"


func after_all() -> void:
	MeshCache.clear_all()
	MeshCache.clear_all(MeshCache.root + "_slab")
	MeshCache.root = MeshCache.DEFAULT_ROOT


func test_generator_builds_what_the_blueprint_builds() -> void:
	var generator := DioramaGenerator.new()
	generator.params = SlabParams.new()
	generator.use_cache = false
	watch_signals(generator)
	add_child_autofree(generator)
	var stats: Dictionary = get_signal_parameters(generator, "generated")[0]
	assert_eq(stats.voxels, 64 * 64)
	assert_eq(stats.placements, 0)
	assert_eq(generator.get_node("Chunks").get_child_count(), 4)


func test_cache_key_differs_between_world_types() -> void:
	assert_ne(SlabParams.new().cache_key(), DioramaParams.new().cache_key())
