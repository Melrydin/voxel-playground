extends GutTest
## A streamed region must look exactly like the same region of a full build, and building
## regions in parallel must not let worker threads disturb each other.

var params: OverworldParams
var plan: DioramaGenerator.WorldPlan
var footprints: Dictionary[StringName, int] = {}
var bounds: Dictionary[StringName, Rect2i] = {}


func before_all() -> void:
	params = OverworldParams.new()
	params.map_size = 256
	params.ground_y = 10
	params.forest_band = 30
	params.river_x = 0.3
	params.river_width = 20
	params.river_meander = 10
	params.puddle_count = 2
	params.terrain_region_chunks = 4
	plan = DioramaGenerator.plan_world(params, AssetLibrary.ASSET_FOLDER)
	for asset_name in plan.assets:
		footprints[asset_name] = AssetPlacer.footprint_of(plan.assets[asset_name])
		bounds[asset_name] = AssetPlacer.footprint_rect_of(plan.assets[asset_name])


func _full_region_arrays(grid: VoxelGrid, region: Vector2i) -> Dictionary:
	var key := Vector3i(region.x, 0, region.y)
	var regions := DioramaGenerator.group_by_region(grid.chunk_keys(), 4)
	var chunks: Array[Vector3i] = []
	chunks.assign(regions[key])
	return DioramaGenerator.mesh_region(grid, plan.palette, key, chunks, 4, params.voxel_size)


func _sorted_vertices(arrays: Dictionary) -> Array:
	var sorted := []
	for surface in ["opaque", "emissive", "water"]:
		if arrays[surface].is_empty():
			continue
		for vertex: Vector3 in arrays[surface][Mesh.ARRAY_VERTEX]:
			sorted.append([surface, vertex.snappedf(0.0001)])
	sorted.sort()
	return sorted


func _build(region: Vector2i) -> RegionResult:
	return RegionBuild.build(params, DefaultPalette.build(), footprints, bounds, region)


func test_region_matches_full_build() -> void:
	var grid := DioramaGenerator.build_grid(params, plan)
	for region in [Vector2i(0, 0), Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1)]:
		var result := _build(region)
		assert_eq(result.region, region)
		var full := _full_region_arrays(grid, region)
		assert_eq(_sorted_vertices(result.terrain), _sorted_vertices(full), str(region))
		var expected_count := 0
		for key in grid.chunk_keys():
			if DioramaGenerator.region_of(key, 4) == Vector3i(region.x, 0, region.y):
				expected_count += grid.chunk_voxel_count(key)
		assert_eq(result.voxel_count, expected_count, str(region))


func test_region_placements_match_place_in() -> void:
	var area := Rect2i(Vector2i(1, 0) * 128, Vector2i(128, 128))
	var expected := plan.blueprint.place_assets_in(footprints, bounds, area)
	var result := _build(Vector2i(1, 0))
	assert_eq(result.placements.size(), expected.size())
	for index in expected.size():
		assert_eq(result.placements[index].asset, expected[index].asset)
		assert_eq(result.placements[index].position, expected[index].position)


func test_parallel_builds_equal_serial() -> void:
	var regions: Array[Vector2i] = [Vector2i(0, 0), Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1)]
	var serial: Array = []
	for region in regions:
		serial.append(_sorted_vertices(_build(region).terrain))
	for round in 2:
		var results: Array[RegionResult] = []
		results.resize(regions.size())
		var build_one := func(index: int) -> void: results[index] = _build(regions[index])
		var task := WorkerThreadPool.add_group_task(build_one, regions.size())
		WorkerThreadPool.wait_for_group_task_completion(task)
		for index in regions.size():
			assert_eq(_sorted_vertices(results[index].terrain), serial[index], str(regions[index]))


## Agents stand on the first empty layer: one lower on the sunken trail than on the meadow.
func test_ground_height_on_trail_and_meadow() -> void:
	var blueprint := params.create_blueprint() as OverworldBlueprint
	var door := blueprint.layout.door()
	var z := door.z + 20
	var on_trail := roundi(blueprint.layout.path_center(z))
	assert_eq(blueprint.ground_height(on_trail, z), params.ground_y - OverworldTerrain.TRAIL_DEPTH)
	assert_eq(blueprint.ground_height(on_trail + 60, z), params.ground_y)


func _index_count(arrays: Dictionary) -> int:
	var total := 0
	for surface in ["opaque", "emissive", "water"]:
		if not arrays[surface].is_empty():
			total += arrays[surface][Mesh.ARRAY_INDEX].size()
	return total


func test_region_far_terrain_has_fewer_triangles() -> void:
	var result := _build(Vector2i(1, 1))
	assert_false(result.terrain_far.is_empty())
	assert_lt(_index_count(result.terrain_far), _index_count(result.terrain) * 0.4)


func test_region_far_terrain_keeps_water() -> void:
	var result := _build(Vector2i(0, 0))
	assert_false(result.terrain.water.is_empty(), "the river crosses region 0, 0")
	assert_false(result.terrain_far.water.is_empty())


## The coarse grid ends at the region edge, so its border walls act as skirts over the
## sub-voxel gap to the fine neighbour.
func test_region_far_terrain_keeps_border_skirts() -> void:
	var result := _build(Vector2i(1, 1))
	var vertices: PackedVector3Array = result.terrain_far.opaque[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = result.terrain_far.opaque[Mesh.ARRAY_NORMAL]
	var skirts := 0
	for index in vertices.size():
		if is_zero_approx(vertices[index].x) and absf(normals[index].x) > 0.5:
			skirts += 1
	assert_gt(skirts, 0)


func test_zero_lod_distance_builds_no_far_terrain() -> void:
	params.terrain_lod_distance = 0.0
	var result := _build(Vector2i(1, 1))
	params.terrain_lod_distance = 45.0
	assert_true(result.terrain_far.is_empty())


## The ground is a surface voxel over a uniform dark layer; plain majority downsampling kept only
## the dark layer, so the far meadow lost its light and dark patches.
func test_region_far_terrain_keeps_meadow_patches() -> void:
	var palette := DefaultPalette.build()
	var meadow := PackedFloat32Array()
	for name in [&"meadow_light", &"meadow_mid", &"meadow_dark"]:
		meadow.append(palette.color_id_of(palette.id_of(name)))
	var found := {}
	for region in [Vector2i(1, 1), Vector2i(1, 0)]:
		var uvs: PackedVector2Array = _build(region).terrain_far.opaque[Mesh.ARRAY_TEX_UV]
		for uv in uvs:
			if meadow.has(uv.y):
				found[uv.y] = true
	assert_gte(found.size(), 2, "far meadow keeps more than one patch colour")


## The trail and the river bed are one voxel thick, so a coarse cell holds only half of its fine
## cells; with the assets' threshold of five they became holes showing the fallback ground.
func test_coarse_terrain_covers_every_column_where_the_trail_and_river_run() -> void:
	var blueprint := params.create_blueprint() as OverworldBlueprint
	var trail_x := roundi(blueprint.layout.path_center(200))
	# Region 0, 0 holds the river; this one the trail, which starts below z = 128.
	for region in [Vector2i(0, 0), Vector2i(trail_x / 128, 1)]:
		assert_eq(_empty_coarse_columns(blueprint, region), 0, str(region))


func _empty_coarse_columns(blueprint: WorldBlueprint, region: Vector2i) -> int:
	var area := Rect2i(region * 128, Vector2i(128, 128))
	var grid := VoxelGrid.new()
	var palette := DefaultPalette.build()
	blueprint.build_terrain_region(grid, palette, area.grow(1))
	var pivot := Vector3i(area.position.x, 0, area.position.y)
	var coarse := CoarseTerrain.downsample(grid, palette, pivot, 64).grid
	for key in coarse.chunk_keys():
		assert_true(key.x >= 0 and key.z >= 0 and key.x < 2 and key.z < 2, str(key))
	var empty_columns := 0
	for x in 64:
		for z in 64:
			var solid := false
			for y in range(0, 64):
				solid = solid or coarse.get_voxel(Vector3i(x, y, z)) != 0
			empty_columns += int(not solid)
	return empty_columns
