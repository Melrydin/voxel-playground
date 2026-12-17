extends GutTest
## A streamed region must look exactly like the same region of a full build, and building
## regions in parallel must not let worker threads disturb each other.

var params: OverworldParams
var plan: WorldGenerator.WorldPlan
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
	plan = WorldGenerator.plan_world(params, AssetLibrary.ASSET_FOLDER)
	for asset_name in plan.assets:
		footprints[asset_name] = AssetPlacer.footprint_of(plan.assets[asset_name])
		bounds[asset_name] = AssetPlacer.footprint_rect_of(plan.assets[asset_name])


func _full_region_arrays(grid: VoxelGrid, region: Vector2i) -> Dictionary:
	var key := Vector3i(region.x, 0, region.y)
	var regions := WorldGenerator.group_by_region(grid.chunk_keys(), 4)
	var chunks: Array[Vector3i] = []
	chunks.assign(regions[key])
	return WorldGenerator.mesh_region(grid, plan.palette, key, chunks, 4, params.voxel_size)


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


## Both padding paths must produce the same region bytes.
func test_perf_28_6() -> void:
	if (
		not VoxelMesher.is_native_enabled()
		or not ClassDB.class_has_method(VoxelMesher.NATIVE_CLASS, &"build_arrays_from_neighbours")
	):
		pending("needs the native library with build_arrays_from_neighbours")
		return
	var reference := params.duplicate() as OverworldParams
	reference.native_padding = false
	var before := RegionBuild.build(reference, DefaultPalette.build(), {}, {}, Vector2i(1, 1))
	var after := RegionBuild.build(params, DefaultPalette.build(), {}, {}, Vector2i(1, 1))
	assert_eq(var_to_bytes(after.terrain), var_to_bytes(before.terrain))


func test_region_matches_full_build() -> void:
	var grid := WorldGenerator.build_grid(params, plan)
	for region in [Vector2i(0, 0), Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1)]:
		var result := _build(region)
		assert_eq(result.region, region)
		var full := _full_region_arrays(grid, region)
		assert_eq(_sorted_vertices(result.terrain), _sorted_vertices(full), str(region))
		var expected_count := 0
		for key in grid.chunk_keys():
			if WorldGenerator.region_of(key, 4) == Vector3i(region.x, 0, region.y):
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


func test_empty_region_has_no_payload() -> void:
	var report := RegionMetrics.describe({})
	assert_eq(report.quad_count, 0)
	assert_eq(report.array_bytes, 0)


func test_cube_has_six_directions_and_counts_index_bytes() -> void:
	var grid := VoxelGrid.new()
	var palette := DefaultPalette.build()
	grid.set_voxel(Vector3i.ONE, palette.id_of(&"brick"))
	var part := VoxelMesher.build_chunk_arrays(grid, palette, Vector3i.ZERO, 0.05)
	var report := RegionMetrics.describe(part)
	assert_eq(report.directions, PackedInt32Array([1, 1, 1, 1, 1, 1]))
	assert_eq(report.surfaces.opaque, 6)
	assert_eq(report.surfaces.water, 0)
	assert_eq(report.array_bytes, 24 * (12 + 12 + 16 + 8) + 36 * 4)


func test_region_measurement_is_opt_in() -> void:
	assert_true(_build(Vector2i.ZERO).metrics.is_empty())
	var measured := RegionBuild.build(params, DefaultPalette.build(), {}, {}, Vector2i.ZERO, true)
	assert_gt(measured.metrics.quad_count, 0)
	assert_gt(measured.metrics.surfaces.water, 0)
	assert_gte(measured.metrics.columns_ms, 0.0)
	assert_gte(measured.metrics.meshing_ms, 0.0)


func test_surface_directions_survive_region_aggregation() -> void:
	var grid := VoxelGrid.new()
	var palette := DefaultPalette.build()
	grid.set_voxel(Vector3i.ONE, palette.id_of(&"brick"))
	grid.set_voxel(Vector3i(2, 1, 1), palette.id_of(&"water"))
	var terrain := VoxelMesher.build_chunk_arrays(grid, palette, Vector3i.ZERO, 0.05)
	var record := RegionMetrics.describe(terrain)
	for phase: String in RegionMetrics.PHASES:
		record[phase] = 0.0
	var report := RegionMetrics.summarize([record, record])
	assert_eq(report.directions_by_surface.opaque, [0, 2, 2, 2, 2, 2])
	assert_eq(report.directions_by_surface.water, [2, 0, 2, 2, 2, 2])
	assert_eq(report.directions_by_surface.emissive, [0, 0, 0, 0, 0, 0])
	assert_eq(report.directions, [2, 2, 4, 4, 4, 4])


## The colour8 trial must change only the vertex format: same quads, columns kept in COLOR.a.
func test_color8_region_drops_uv_and_keeps_geometry() -> void:
	var trial := params.duplicate() as OverworldParams
	trial.streaming = true
	trial.terrain_color8 = true
	var reference := params.duplicate() as OverworldParams
	reference.streaming = true
	reference.terrain_color8 = false
	var region := Vector2i(1, 1)
	var before := RegionBuild.build(reference, DefaultPalette.build(), {}, {}, region)
	var after := RegionBuild.build(trial, DefaultPalette.build(), {}, {}, region)
	for surface in ["opaque", "emissive", "water"]:
		if before.terrain[surface].is_empty():
			assert_true(after.terrain[surface].is_empty())
			continue
		var old_surface: Array = before.terrain[surface]
		var new_surface: Array = after.terrain[surface]
		assert_null(new_surface[Mesh.ARRAY_TEX_UV])
		assert_eq(new_surface[Mesh.ARRAY_VERTEX], old_surface[Mesh.ARRAY_VERTEX])
		assert_eq(new_surface[Mesh.ARRAY_INDEX], old_surface[Mesh.ARRAY_INDEX])
		var uvs: PackedVector2Array = old_surface[Mesh.ARRAY_TEX_UV]
		var colors: PackedColorArray = new_surface[Mesh.ARRAY_COLOR]
		for index in uvs.size():
			assert_eq(roundi(colors[index].a * 255.0), roundi(uvs[index].y))


func test_color8_needs_a_streaming_world() -> void:
	var trial := OverworldParams.new()
	trial.streaming = false
	trial.terrain_color8 = true
	assert_false(trial.uses_color8_terrain())
	trial.streaming = true
	assert_true(trial.uses_color8_terrain())


## The compact vertex format is the standard for streamed terrain; only an explicit opt-out brings the UV stream back.
func test_streamed_terrain_is_color8_by_default() -> void:
	var fresh := OverworldParams.new()
	assert_true(fresh.uses_color8_terrain())
	var built := RegionBuild.build(fresh, DefaultPalette.build(), {}, {}, Vector2i(1, 1))
	assert_null(built.terrain.opaque[Mesh.ARRAY_TEX_UV])
