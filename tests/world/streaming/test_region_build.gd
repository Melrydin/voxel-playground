extends GutTest

const PACK_FOLDERS: Array[String] = [PlaygroundParams.ASSET_FOLDER]
## Streamed region builds must agree across worker threads.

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
	plan = WorldGenerator.plan_world(params, PACK_FOLDERS)
	for asset_name in plan.assets:
		footprints[asset_name] = AssetPlacer.footprint_of(plan.assets[asset_name])
		bounds[asset_name] = AssetPlacer.footprint_rect_of(plan.assets[asset_name])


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
	var report := RegionBuild.describe_metrics({})
	assert_eq(report.quad_count, 0)
	assert_eq(report.array_bytes, 0)


func test_cube_has_six_directions_and_counts_index_bytes() -> void:
	var grid := VoxelGrid.new()
	var palette := DefaultPalette.build()
	grid.set_voxel(Vector3i.ONE, palette.id_of(&"brick"))
	var part := VoxelMesher.build_chunk_arrays(grid, palette, Vector3i.ZERO, 0.05)
	var report := RegionBuild.describe_metrics(part)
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
	var record := RegionBuild.describe_metrics(terrain)
	for phase: String in RegionMetrics.PHASES:
		record[phase] = 0.0
	var report := RegionMetrics.summarize([record, record])
	assert_eq(report.directions_by_surface.opaque, [0, 2, 2, 2, 2, 2])
	assert_eq(report.directions_by_surface.water, [2, 0, 2, 2, 2, 2])
	assert_eq(report.directions_by_surface.emissive, [0, 0, 0, 0, 0, 0])
	assert_eq(report.directions, [2, 2, 4, 4, 4, 4])


## Streamed terrain uses the compact vertex format: only the format changes, the quads stay and
## the palette columns move from UV.y into COLOR.a.
func test_color8_region_drops_uv_and_keeps_geometry() -> void:
	var streamed := params.duplicate() as OverworldParams
	streamed.streaming = true
	var reference := params.duplicate() as OverworldParams
	reference.streaming = false
	var region := Vector2i(1, 1)
	var before := RegionBuild.build(reference, DefaultPalette.build(), {}, {}, region)
	var after := RegionBuild.build(streamed, DefaultPalette.build(), {}, {}, region)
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


func test_streamed_shaders_match_the_terrain_format() -> void:
	var world := OverworldParams.new()
	world.streaming = false
	var whole := WorldMaterials.new(world)
	assert_eq(whole.water.shader, WorldMaterials.WATER_SHADER)
	world.streaming = true
	var streamed := WorldMaterials.new(world).make_streamed_materials(world.voxel_size)
	for surface in ["opaque", "emissive", "water"]:
		var material: ShaderMaterial = streamed[surface]
		assert_true(material.shader.code.begins_with("#define TERRAIN_COLOR8"))


## The compact vertex format is the standard for streamed terrain.
func test_streamed_terrain_is_color8_by_default() -> void:
	var fresh := OverworldParams.new()
	assert_true(fresh.streaming)
	var built := RegionBuild.build(fresh, DefaultPalette.build(), {}, {}, Vector2i(1, 1))
	assert_null(built.terrain.opaque[Mesh.ARRAY_TEX_UV])
