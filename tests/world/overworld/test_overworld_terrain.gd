extends GutTest
## The overworld ground: TerrainBuilder's meadow, green shade under the edge forest, a river one voxel
## below the meadow with stones poking out, and puddles sunk into the path.

var params: OverworldParams
var layout: OverworldLayout
var grid: VoxelGrid
var palette: VoxelPalette
var top: int


func before_all() -> void:
	params = _small()
	layout = OverworldLayout.new(params)
	palette = DefaultPalette.build()
	grid = _build(params)
	top = params.ground_y - 1


static func _small() -> OverworldParams:
	var small := OverworldParams.new()
	small.map_size = 256
	small.ground_y = 10
	small.forest_band = 30
	small.river_x = 0.3
	small.river_width = 20
	small.river_meander = 10
	small.puddle_count = 2
	return small


static func _build(world: OverworldParams) -> VoxelGrid:
	var built := VoxelGrid.new()
	OverworldTerrain.build(built, DefaultPalette.build(), world, OverworldLayout.new(world))
	return built


func _ids(names: Array) -> Array:
	return names.map(func(material_name: StringName) -> int: return palette.id_of(material_name))


func _is_stone(id: int) -> bool:
	return _ids([&"river_stone", &"river_stone_dark"]).has(id)


func test_river_surface_is_water_one_below_meadow() -> void:
	var water := _ids([&"water", &"water_deep"])
	var water_cells := 0
	for z in params.map_size:
		var centre := roundi(layout.river_center(z))
		if _is_stone(grid.get_voxel(Vector3i(centre, top, z))):
			continue
		assert_has(water, grid.get_voxel(Vector3i(centre, top - 1, z)), "z %d" % z)
		assert_eq(grid.get_voxel(Vector3i(centre, top, z)), 0, "z %d" % z)
		water_cells += 1
	assert_gt(water_cells, params.map_size * 0.8)


func test_river_stones_poke_out_of_the_river() -> void:
	var stones := layout.river_stones()
	assert_gt(stones.size(), 2)
	for stone in stones:
		assert_true(layout.is_river(stone.x, stone.y), str(stone))
		assert_true(_is_stone(grid.get_voxel(Vector3i(stone.x, top, stone.y))), str(stone))
		var side := Vector3i(stone.x + 3, top, stone.y)
		assert_true(_is_stone(grid.get_voxel(side)), "ref3's stones are boulders, not pebbles")


func test_nothing_grows_out_of_the_water() -> void:
	for z in params.map_size:
		for x in params.map_size:
			if layout.is_river(x, z) and not _is_stone(grid.get_voxel(Vector3i(x, top, z))):
				assert_eq(grid.get_voxel(Vector3i(x, top + 1, z)), 0, "%d, %d" % [x, z])


func test_puddles_are_recessed_water_on_the_path() -> void:
	for puddle in layout.puddle_centres():
		assert_eq(grid.get_voxel(Vector3i(puddle.x, top, puddle.y)), 0)
		assert_eq(grid.get_voxel(Vector3i(puddle.x, top - 1, puddle.y)), 0)
		assert_eq(grid.get_voxel(Vector3i(puddle.x, top - 2, puddle.y)), palette.id_of(&"water"))
	var door := layout.door()
	var dry := _ids([&"trail_earth", &"trail_earth_light", &"trail_earth_dark", &"trail_pebble"])
	assert_eq(grid.get_voxel(Vector3i(door.x, top, door.z + 2)), 0)
	assert_has(dry, grid.get_voxel(Vector3i(door.x, top - 1, door.z + 2)))


func test_path_has_dry_earth_and_muddy_puddle_edges() -> void:
	var colours: Dictionary[StringName, int] = {}
	for z in range(layout.door().z, params.map_size):
		var center := roundi(layout.path_center(z))
		for x in range(center - 25, center + 26):
			var id := grid.get_voxel(Vector3i(x, top - 1, z))
			if id == 0 or not layout.is_on_path(x, z):
				continue
			var name := palette.get_def(id).name
			colours[name] = colours.get(name, 0) + 1
	for material in [&"trail_earth", &"trail_earth_light", &"trail_earth_dark", &"trail_mud"]:
		assert_gt(colours.get(material, 0), 0, str(material))


func test_meadow_and_forest_floor() -> void:
	var cabin := layout.cabin_position()
	var meadow := _ids([&"meadow_dark", &"meadow_mid", &"meadow_light"])
	assert_has(meadow, grid.get_voxel(Vector3i(cabin.x + 40, top, cabin.z - 40)))
	var shade := _ids([&"meadow_dark", &"undergrowth", &"undergrowth_light"])
	for z in range(0, params.map_size, 7):
		var id := grid.get_voxel(Vector3i(params.map_size - 4, top, z))
		if not layout.is_river(params.map_size - 4, z):
			assert_has(shade, id, "ref3's forest stands on green, not on bare earth (z %d)" % z)


func test_grass_tufts_are_sparse_on_the_meadow() -> void:
	var meadow := _ids([&"meadow_dark", &"meadow_mid", &"meadow_light"])
	var grass := palette.id_of(&"grass_tuft")
	var meadow_cells := 0
	var grass_cells := 0
	for z in params.map_size:
		for x in params.map_size:
			if grid.get_voxel(Vector3i(x, top, z)) in meadow:
				meadow_cells += 1
				if grid.get_voxel(Vector3i(x, top + 1, z)) == grass:
					grass_cells += 1
	assert_between(float(grass_cells) / meadow_cells, 0.004, 0.014)


func test_deterministic_per_seed() -> void:
	var again := _build(params)
	for key in grid.chunk_keys():
		assert_eq(again.get_chunk(key), grid.get_chunk(key), str(key))


static func _build_region(world: OverworldParams, area: Rect2i) -> VoxelGrid:
	var built := VoxelGrid.new()
	OverworldTerrain.build_region(
		built, DefaultPalette.build(), world, OverworldLayout.new(world), area
	)
	return built


func test_region_overwrites_generated_cells_and_preserves_other_voxels() -> void:
	var world := _small()
	world.flower_density = 1.0
	var world_layout := OverworldLayout.new(world)
	var area := Rect2i(164, 87, 9, 3)
	var expected := _build_region(world, area)
	var built := VoxelGrid.new()
	var marker := palette.id_of(&"hidden")
	var meadow := Vector3i(168, top, 88)
	var generated := [meadow, meadow + Vector3i.DOWN, meadow + Vector3i.UP * 3]
	var preserved := [meadow + Vector3i.UP * 4, Vector3i(163, top, 88), Vector3i(0, top, 0)]
	for position: Vector3i in generated + preserved:
		built.set_voxel(position, marker)
	OverworldTerrain.build_region(built, palette, world, world_layout, area)
	for position: Vector3i in generated:
		assert_ne(expected.get_voxel(position), 0, "generated at %s" % position)
		assert_eq(
			built.get_voxel(position), expected.get_voxel(position), "overwritten at %s" % position
		)
	for position: Vector3i in preserved:
		assert_eq(built.get_voxel(position), marker, "preserved at %s" % position)


func test_region_clears_the_puddle_surface_in_a_populated_grid() -> void:
	var puddle := layout.puddle_centres()[0]
	var built := VoxelGrid.new()
	var marker := palette.id_of(&"hidden")
	var surface := Vector3i(puddle.x, top - 1, puddle.y)
	built.fill_box(surface + Vector3i.DOWN, surface + Vector3i.UP, marker)
	OverworldTerrain.build_region(built, palette, params, layout, Rect2i(puddle, Vector2i.ONE))
	assert_eq(built.get_voxel(surface), 0)
	assert_eq(built.get_voxel(surface + Vector3i.DOWN), palette.id_of(&"water"))
	assert_eq(built.get_voxel(surface + Vector3i.UP), marker)


## Pins the native column output from 566178a across the river, boulders and puddled trail.
func test_native_region_cutout_matches_pre_ring_voxels() -> void:
	var built := _build_region(params, Rect2i(48, 128, 112, 112))
	assert_eq(
		_hash_chunks(built), "c8ac3c08349ade61f9e4eefb8d32300f4e3ce09f864e7f59d50159e853ebc32f"
	)


static func _hash_chunks(built: VoxelGrid) -> String:
	var keys := built.chunk_keys()
	keys.sort()
	var digest := HashingContext.new()
	digest.start(HashingContext.HASH_SHA256)
	var encoded_key := PackedByteArray()
	encoded_key.resize(12)
	for key in keys:
		encoded_key.encode_s32(0, key.x)
		encoded_key.encode_s32(4, key.y)
		encoded_key.encode_s32(8, key.z)
		digest.update(encoded_key)
		digest.update(built.get_chunk(key))
	return digest.finish().hex_encode()


func _assert_region_matches(area: Rect2i) -> void:
	var region := _build_region(params, area)
	var mismatches := 0
	var outside := 0
	for z in range(area.position.y - 2, area.end.y + 2):
		for x in range(area.position.x - 2, area.end.x + 2):
			for y in range(0, params.ground_y + 8):
				var position := Vector3i(x, y, z)
				if area.has_point(Vector2i(x, z)):
					mismatches += int(region.get_voxel(position) != grid.get_voxel(position))
				else:
					outside += int(region.get_voxel(position) != 0)
	assert_eq(mismatches, 0, "voxels inside %s differ from the full build" % area)
	assert_eq(outside, 0, "nothing is written outside %s" % area)


## Streaming builds regions alone; cutting through a puddle or a boulder must still give
## exactly the voxels a full build puts there.
func test_region_through_puddle_matches_full_build() -> void:
	var centre := layout.puddle_centres()[0]
	_assert_region_matches(Rect2i(centre - Vector2i(30, 30), Vector2i(60, 60)))


func test_region_through_stone_matches_full_build() -> void:
	var stone := layout.river_stones()[0]
	_assert_region_matches(Rect2i(stone - Vector2i(40, 40), Vector2i(40, 80)))


## Agents stand on what the terrain builds: a villager on the sunk path must not float.
func test_blueprint_ground_matches_the_built_top() -> void:
	var blueprint := OverworldBlueprint.new(params)
	var door := layout.door()
	var on_path := Vector2i(roundi(layout.path_center(door.z + 20)), door.z + 20)
	var meadow := Vector2i(door.x + 60, door.z - 60)
	for spot in [on_path, meadow]:
		var height := blueprint.ground_height(spot.x, spot.y)
		assert_ne(grid.get_voxel(Vector3i(spot.x, height - 1, spot.y)), 0, "top at %s" % spot)
		assert_eq(grid.get_voxel(Vector3i(spot.x, height, spot.y)), 0, "air above %s" % spot)


func test_blueprint_keeps_agents_out_of_the_river() -> void:
	var blueprint := OverworldBlueprint.new(params)
	var z := params.map_size / 2
	assert_false(blueprint.is_walkable_ground(roundi(layout.river_center(z)), z))
	assert_true(blueprint.is_walkable_ground(layout.door().x + 40, z))
