extends SceneTree
## Splits the meshing time of 16 overworld regions into padding, native meshing and merging,
## next to the total of RegionBuild. The padded, native and merge phases always time the script
## path. The total and the hash follow the effective padding: native by default, `-- --chunk-padding=script`
## selects the reference path.
## Prints one `phases` line; the hash covers every region array.

const CATEGORY := "RegionPhases"
const REGIONS_PER_SIDE := 4
const TIMED_ROUNDS := 4
const SURFACES: Array[String] = ["opaque", "emissive", "water"]

var _params := OverworldParams.new()
var _palette := DefaultPalette.build()
var _palette_dict: Dictionary
var _face_dict: Dictionary


func _initialize() -> void:
	Log.min_level = Log.Level.INFO
	if not VoxelMesher.is_native_enabled():
		Log.error("region_phases needs the native mesher (set VOXEL_REQUIRE_NATIVE=1)", CATEGORY)
		quit(1)
		return
	_params.terrain_color8 = false
	if not _select_padding():
		quit(1)
		return
	_palette_dict = VoxelMesher.PaletteTable.new(_palette).to_dictionaries()
	_face_dict = VoxelMesher.make_face_table_copy().to_dictionaries()
	_run()
	quit()


## `--chunk-padding=native|script`; other values are warned about and ignored, like in the game.
## An explicit native trial needs the library's neighbour method, otherwise it would time the script padding;
## the default only falls back with a warning.
func _select_padding() -> bool:
	var explicit_native := false
	for argument in OS.get_cmdline_user_args():
		if not argument.begins_with("--chunk-padding="):
			continue
		var mode := argument.trim_prefix("--chunk-padding=")
		if not ["native", "script"].has(mode):
			Log.warn("ignoring --chunk-padding=%s (native or script)" % mode, CATEGORY)
			continue
		_params.native_padding = mode == "native"
		explicit_native = _params.native_padding
	if not _params.native_padding or VoxelMesher.effective_padding(true) == &"native":
		return true
	if explicit_native:
		Log.error(
			"--chunk-padding=native needs build_arrays_from_neighbours in the library", CATEGORY
		)
		return false
	Log.warn("no build_arrays_from_neighbours in the library, timing the script padding", CATEGORY)
	return true


func _run() -> void:
	var best := {"padded": 0.0, "native": 0.0, "merge": 0.0, "total": 0.0}
	var hashing := HashingContext.new()
	hashing.start(HashingContext.HASH_SHA256)
	for z in REGIONS_PER_SIDE:
		for x in REGIONS_PER_SIDE:
			var region_best := _measure_region(Vector2i(x, z), hashing)
			for phase: String in best:
				best[phase] += region_best[phase]
	Log.info(
		(
			"phases padding=%s padded_ms=%.1f native_ms=%.1f merge_ms=%.1f total_ms=%.1f hash=%s"
			% [
				VoxelMesher.effective_padding(_params.native_padding),
				best.padded,
				best.native,
				best.merge,
				best.total,
				hashing.finish().hex_encode().substr(0, 16)
			]
		),
		CATEGORY
	)


## Round 0 only warms up (and feeds the hash); every phase keeps its minimum over the timed rounds.
func _measure_region(region: Vector2i, hashing: HashingContext) -> Dictionary:
	var fixture := _build_fixture(region)
	var best := {}
	for round_index in TIMED_ROUNDS + 1:
		var phases := _time_phases(fixture)
		var result := RegionBuild.build(_params, _palette, {}, {}, region, true)
		phases.total = result.metrics.meshing_ms
		if round_index == 0:
			_hash_result(hashing, result)
			continue
		for phase: String in phases:
			best[phase] = minf(best.get(phase, INF), phases[phase])
	return best


func _build_fixture(region: Vector2i) -> Dictionary:
	var size := _params.terrain_region_chunks * VoxelGrid.CHUNK_SIZE
	var grid := VoxelGrid.new()
	_params.create_blueprint().build_terrain_region(
		grid, _palette, Rect2i(region * size, Vector2i(size, size)).grow(1)
	)
	var key := Vector3i(region.x, 0, region.y)
	return {
		"grid": grid,
		"key": key,
		"own": RegionBuild.own_chunks(grid, key, _params.terrain_region_chunks)
	}


func _time_phases(fixture: Dictionary) -> Dictionary:
	var grid: VoxelGrid = fixture.grid
	var origin: Vector3i = fixture.key * _params.terrain_region_chunks * VoxelGrid.CHUNK_SIZE
	var parts: Array[Dictionary] = []
	var offsets := PackedVector3Array()
	var padded_us := 0
	var native_us := 0
	for chunk: Vector3i in fixture.own:
		var started := Time.get_ticks_usec()
		var padded := VoxelMesher.build_padded(grid, chunk)
		var padded_done := Time.get_ticks_usec()
		var arrays: Dictionary = ClassDB.class_call_static(
			VoxelMesher.NATIVE_CLASS,
			&"build_arrays",
			padded,
			grid.get_chunk(chunk),
			_palette_dict,
			_face_dict,
			_params.voxel_size
		)
		native_us += Time.get_ticks_usec() - padded_done
		padded_us += padded_done - started
		parts.append(arrays)
		offsets.append(Vector3(chunk * VoxelGrid.CHUNK_SIZE - origin) * _params.voxel_size)
	var merge_started := Time.get_ticks_usec()
	VoxelMeshArrays.merge_arrays(parts, offsets)
	return {
		"padded": padded_us / 1000.0,
		"native": native_us / 1000.0,
		"merge": (Time.get_ticks_usec() - merge_started) / 1000.0
	}


func _hash_result(hashing: HashingContext, result: RegionResult) -> void:
	for surface in SURFACES:
		for array in result.terrain[surface]:
			hashing.update(var_to_bytes(array))
