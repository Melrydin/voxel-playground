extends GutTest
## The generator must build any world a WorldParams describes, not only the overworld; every
## world plugs in through the same blueprint.


## A world that places nothing and lays a flat 64 × 64 slab.
class SlabBlueprint:
	extends WorldBlueprint

	func build_terrain(grid: VoxelGrid, palette: VoxelPalette) -> void:
		grid.fill_box(Vector3i.ZERO, Vector3i(63, 0, 63), palette.id_of(&"solid"))


class SlabParams:
	extends WorldParams

	func world_size() -> int:
		return 64

	func create_blueprint() -> WorldBlueprint:
		return SlabBlueprint.new()

	func cache_suffix() -> String:
		return "_slab"


const ASSET_CACHE := "user://voxel_cache_test_assets_blueprint"
const TERRAIN_CACHE := "user://voxel_cache_test_terrain_blueprint"


func after_all() -> void:
	MeshCache.clear_all(TERRAIN_CACHE)
	MeshCache.clear_all(ASSET_CACHE)
	MeshCache.clear_all(ASSET_CACHE + AssetLibrary.LOD_CACHE_SUFFIX)


func test_generator_builds_what_the_blueprint_builds() -> void:
	var generator := WorldGenerator.new()
	generator.params = SlabParams.new()
	generator.use_cache = false
	generator.asset_cache_root = ASSET_CACHE
	generator.obsolete_cache_roots = []
	watch_signals(generator)
	add_child_autofree(generator)
	var stats: Dictionary = get_signal_parameters(generator, "generated")[0]
	assert_eq(stats.voxels, 64 * 64)
	assert_eq(stats.placements, 0)
	assert_eq(generator.get_node("Chunks").get_child_count(), 1, "four chunks, one region")


func test_cache_key_differs_between_world_types() -> void:
	assert_ne(SlabParams.new().cache_key(), OverworldParams.new().cache_key())


func test_empty_placement_loads_no_meshes() -> void:
	MeshCache.clear_all(ASSET_CACHE)
	var lod_cache := ASSET_CACHE + AssetLibrary.LOD_CACHE_SUFFIX
	MeshCache.clear_all(lod_cache)
	var generator := WorldGenerator.new()
	generator.params = SlabParams.new()
	generator.use_cache = false
	generator.asset_cache_root = ASSET_CACHE
	generator.obsolete_cache_roots = []
	generator.terrain_cache_base = TERRAIN_CACHE
	add_child_autofree(generator)
	for cache_root in [ASSET_CACHE, lod_cache]:
		assert_true(
			(
				not DirAccess.dir_exists_absolute(cache_root)
				or DirAccess.get_directories_at(cache_root).is_empty()
			),
			cache_root
		)
	assert_false(DirAccess.dir_exists_absolute(TERRAIN_CACHE), "terrain cache is disabled")


func test_cache_key_changes_with_params() -> void:
	var params := OverworldParams.new()
	var key := params.cache_key()
	params.world_seed = 2
	assert_ne(params.cache_key(), key)
	params.world_seed = 1
	params.oak_spacing += 1
	assert_ne(params.cache_key(), key)


## Worlds that cannot build a part alone (the slab) still build everything when asked for
## a region; the overworld builds only the region.
func test_region_build_falls_back_to_full_build() -> void:
	var grid := VoxelGrid.new()
	SlabBlueprint.new().build_terrain_region(grid, VoxelPalette.build_default(), Rect2i(0, 0, 8, 8))
	assert_eq(grid.voxel_count(), 64 * 64)


func test_overworld_region_build_stays_in_area() -> void:
	var params := OverworldParams.new()
	params.map_size = 128
	params.forest_band = 20
	params.river_width = 12
	params.river_meander = 6
	var grid := VoxelGrid.new()
	params.create_blueprint().build_terrain_region(
		grid, DefaultPalette.build(), Rect2i(64, 64, 16, 16)
	)
	var bounds := grid.bounds()
	assert_eq(Vector2(bounds.position.x, bounds.position.z), Vector2(64, 64))
	assert_eq(Vector2(bounds.size.x, bounds.size.z), Vector2(16, 16))


func test_overworld_places_assets_per_area() -> void:
	var params := OverworldParams.new()
	var blueprint := params.create_blueprint()
	var footprints: Dictionary[StringName, int] = {&"oak_1": 19, &"bush_1": 9, &"cabin": 40}
	var area := Rect2i(300, 300, 256, 256)
	var full := blueprint.place_assets(footprints)
	var inside := full.filter(
		func(placement: AssetPlacement) -> bool:
			return area.has_point(Vector2i(placement.position.x, placement.position.z))
	)
	var alone := blueprint.place_assets_in(footprints, {}, area)
	assert_eq(alone.size(), inside.size())
	assert_gt(alone.size(), 0)


## The addon's agent code asks the blueprint for a door and a path; the base defaults are empty,
## so a world without them still works.
func test_door_and_path_default_to_empty() -> void:
	var blueprint := WorldBlueprint.new()
	assert_eq(blueprint.door_offset(&"cabin"), Vector2i.ZERO)
	assert_true(blueprint.path_points().is_empty())


func test_overworld_blueprint_hands_over_door_and_path() -> void:
	var blueprint := OverworldParams.new().create_blueprint()
	var door := OverworldLayout.CABIN_DOOR_OFFSET
	assert_eq(blueprint.door_offset(&"cabin"), Vector2i(door.x, door.z))
	assert_eq(blueprint.door_offset(&"oak_1"), Vector2i.ZERO)
	assert_eq(blueprint.path_points(), blueprint.layout.path_points())


## The terrain used to take the placements as an argument; it must not depend on them, so
## regions can build it without placing anything first.
func test_terrain_ignores_placements() -> void:
	var params := OverworldParams.new()
	params.map_size = 128
	params.forest_band = 20
	params.river_width = 12
	params.river_meander = 6
	var plan := WorldGenerator.WorldPlan.new()
	plan.palette = DefaultPalette.build()
	plan.blueprint = params.create_blueprint()
	var without := WorldGenerator.build_grid(plan)
	plan.placements = plan.blueprint.place_assets({&"oak_1": 19, &"cabin": 40})
	assert_gt(plan.placements.size(), 0)
	var with_placements := WorldGenerator.build_grid(plan)
	assert_eq(with_placements.chunk_keys(), without.chunk_keys())
	for key in without.chunk_keys():
		assert_eq(hash(with_placements.get_chunk(key)), hash(without.get_chunk(key)), str(key))


func test_host_defaults_do_not_inherit_playground_rules() -> void:
	var params := SlabParams.new()
	assert_true(params.still_assets.is_empty())
	assert_true(params.full_shadow_assets.is_empty())
	assert_true(params.leafless_variants.is_empty())
	assert_eq(params.initial_placement_size, 0.0)
	assert_eq(params.palette().materials.size(), 1)
	assert_true(params.palette().has(&"solid"))
	var scene := preload("res://addons/voxel-mesher/scenes/voxel_world.tscn").instantiate()
	autofree(scene)
	assert_true(scene.get_node("WorldGenerator").asset_folders.is_empty())
