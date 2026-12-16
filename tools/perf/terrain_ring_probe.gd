extends SceneTree
## Compares actual ArrayMesh builds over identical terrain footprints on the 1 km map.
## -- --terrain-rings=<1..5> --screenshot=/absolute/path.png draws a static ring plan instead.

const CATEGORY := "TerrainRingProbe"
const PAIRS := 5
const CORNER := Vector2i(4096, 10240)

var _params := OverworldParams.new()
var _palette := DefaultPalette.build()
var _flags := ExperimentFlags.new()


func _initialize() -> void:
	Log.min_level = Log.Level.INFO
	_params.map_size = 20000
	_params.world_seed = 1
	_params.terrain_region_chunks = 8
	_params.voxel_size = 0.05
	var options := CliOptions.parse(OS.get_cmdline_user_args())
	if options.has("screenshot"):
		_save_experiment.call_deferred(options)
		return
	Log.info("map=20000 seed=1 chunks=8 voxel=0.05 backend=%s" % VoxelMesher.backend_id(), CATEGORY)
	for level in range(1, 4):
		_measure_level(level)
	quit()


func _measure_level(level: int) -> void:
	var edge := TerrainRings.BASE_TILE_VOXELS << level
	var tile_pos := CORNER / edge
	var key := Vector3i(tile_pos.x, level, tile_pos.y)
	_measure_fine(level)
	var warmup := _measure_coarse(key)
	Log.info(
		(
			"level=%d key=%s main=%d edge=%d layout=%d coarse triangles=%d"
			% [level, key, warmup.main, warmup.edge, warmup.layout, warmup.triangles]
		),
		CATEGORY
	)
	var ratios: Array[float] = []
	for pair in PAIRS:
		ratios.append(_measure_pair(key, pair))
	ratios.sort()
	Log.info(
		(
			"level=%d B/A median=%.4f range=%.4f..%.4f"
			% [level, ratios[PAIRS >> 1], ratios.front(), ratios.back()]
		),
		CATEGORY
	)


func _measure_pair(key: Vector3i, pair: int) -> float:
	var fine: Dictionary
	var coarse: Dictionary
	if pair % 2 == 0:
		fine = _measure_fine(key.y)
		coarse = _measure_coarse(key)
	else:
		coarse = _measure_coarse(key)
		fine = _measure_fine(key.y)
	var ratio := float(coarse.usec) / float(fine.usec)
	Log.info(
		(
			"level=%d pair=%d order=%s B/A=%.4f triangles B/A=%d/%d"
			% [
				key.y,
				pair + 1,
				"AB" if pair % 2 == 0 else "BA",
				ratio,
				coarse.triangles,
				fine.triangles
			]
		),
		CATEGORY
	)
	return ratio


func _measure_fine(level: int) -> Dictionary:
	var first := CORNER / TerrainRings.BASE_TILE_VOXELS
	var regions := 1 << level
	var started := Time.get_ticks_usec()
	var triangles := 0
	for z in regions:
		for x in regions:
			var tile := RegionBuild.build(_params, _palette, {}, {}, first + Vector2i(x, z))
			triangles += _mesh_triangles(tile.terrain)
	return {"usec": Time.get_ticks_usec() - started, "triangles": triangles}


func _measure_coarse(key: Vector3i) -> Dictionary:
	var started := Time.get_ticks_usec()
	var tile := FarRegionBuild.build(_params, key)
	var triangles := _mesh_triangles(tile.terrain)
	return {
		"usec": Time.get_ticks_usec() - started,
		"triangles": triangles,
		"main": tile.main_samples,
		"edge": tile.edge_samples,
		"layout": tile.layout_queries,
	}


func _mesh_triangles(terrain: Dictionary) -> int:
	var mesh := VoxelMeshArrays.build_mesh(terrain, null, null)
	var triangles := 0
	if mesh != null:
		for surface in mesh.get_surface_count():
			triangles += mesh.surface_get_array_index_len(surface) / 3
	return triangles


func _save_experiment(options: Dictionary) -> void:
	var level: String = options.get("terrain-rings", "")
	if not level.is_valid_int() or int(level) < 1 or int(level) > 5:
		Log.error("the screenshot requires --terrain-rings=1..5", CATEGORY)
		quit(1)
		return
	_params.terrain_rings = int(level)
	_flags = ExperimentFlags.parse(options)
	_apply_season(options)
	var focus := _focus_of(options)
	var camera := _install_camera(focus * _params.voxel_size, options)
	var metres := camera.ground_view_bounds()
	var view := Rect2(metres.position / _params.voxel_size, metres.size / _params.voxel_size)
	var keys := TerrainRings.tiles(focus, view, _params.map_size, _params.terrain_rings)
	_spawn_plan(keys)
	await CliOptions.save_screenshot_and_quit(self, root, options.screenshot)


## --focus=<x>,<z> in voxels; the default is the corner of the comparison tiles.
func _focus_of(options: Dictionary) -> Vector2:
	var parts := String(options.get("focus", "")).split(",")
	if parts.size() == 2 and parts[0].is_valid_int() and parts[1].is_valid_int():
		return Vector2(int(parts[0]), int(parts[1]))
	return Vector2(CORNER) + Vector2(260, 100)


## --season=<0..4> sets the palette rows and the snow cover, as the overworld's SeasonClock does.
func _apply_season(options: Dictionary) -> void:
	if not options.has("season") or not String(options.season).is_valid_float():
		return
	var season := float(options.season)
	RenderingServer.global_shader_parameter_set(&"season", season)
	RenderingServer.global_shader_parameter_set(&"snow_cover", SeasonState.snow_cover(season))


func _install_camera(focus: Vector2, options: Dictionary) -> OverworldCamera:
	var camera := OverworldCamera.new()
	camera.target = Vector3(focus.x, _params.ground_y * _params.voxel_size, focus.y)
	camera.input_locked = true
	camera.current = true
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = float(options.get("view-size", 82.0))
	camera.pitch_deg = float(options.get("pitch", -56.0))
	camera.yaw_deg = 18.0
	root.add_child(camera)
	var sunlight := DirectionalLight3D.new()
	sunlight.rotation_degrees = Vector3(-50, -20, 0)
	root.add_child(sunlight)
	return camera


func _spawn_plan(keys: Array[Vector3i]) -> void:
	WorldMaterials.apply_palette(_palette)
	var world := WorldMaterials.new(_params)
	world.water = WorldMaterials.make_water_material(_params.create_blueprint().flow_map(), _params)
	var materials := world.terrain_materials(_params)
	var terrain := Node3D.new()
	root.add_child(terrain)
	for key in keys:
		var plan := TerrainSeam.plan_for(key, keys, _flags.seam_mode == ExperimentFlags.SEAM_LOWER)
		var tile := FarRegionBuild.build(_params, key, plan)
		var built_key: Vector3i = tile.key
		var instance := WorldStreamer.make_terrain_instance(tile.terrain, tile.origin, materials)
		instance.name = "tile_%d_%d_%d" % [built_key.x, built_key.y, built_key.z]
		terrain.add_child(instance)
	Log.info(
		"drawn tiles per level %s" % [TerrainRings.tiles_per_level(keys, _params.terrain_rings)],
		CATEGORY
	)
