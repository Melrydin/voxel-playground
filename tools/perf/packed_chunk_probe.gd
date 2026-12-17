extends SceneTree
## Compares CPU array and packed output on the same fixtures, alternating order within each backend.

const CATEGORY := "PackedChunkProbe"
const REGION := Vector3i(1, 0, 3)
const REGION_CHUNKS := 8
const SAMPLE_CHUNK := Vector3i(8, 1, 24)
const SEED := 1
const VOXEL_SIZE := 0.05
const PAIRS := 5
## The CPU side times the path the streamed overworld uses (WorldParams.native_padding).
const NATIVE_PADDING := true

var _palette := DefaultPalette.build()
var _terrain := VoxelGrid.new()
var _keys: Array[Vector3i]
var _checkerboard := VoxelGrid.new()


func _initialize() -> void:
	Log.min_level = Log.Level.INFO
	if (
		not VoxelMesher.is_native_enabled()
		or not NativeExtension.has_native_method(VoxelMesher.NATIVE_CLASS, &"build_packed")
	):
		Log.error("the paired CPU probe requires the native mesher", CATEGORY)
		quit(1)
		return
	_prepare_fixtures()
	_measure_backend(true)
	_measure_backend(false)
	quit()


func _prepare_fixtures() -> void:
	var params := OverworldParams.new()
	params.world_seed = SEED
	params.terrain_region_chunks = REGION_CHUNKS
	params.voxel_size = VOXEL_SIZE
	var width := VoxelGrid.CHUNK_SIZE * REGION_CHUNKS
	var area := Rect2i(Vector2i(REGION.x, REGION.z) * width, Vector2i(width, width))
	params.create_blueprint().build_terrain_region(_terrain, _palette, area.grow(1))
	_keys = RegionBuild.own_chunks(_terrain, REGION, REGION_CHUNKS)
	_keys.sort()
	var brick := _palette.id_of(&"brick")
	for z in VoxelGrid.CHUNK_SIZE:
		for y in VoxelGrid.CHUNK_SIZE:
			for x in range((y + z) % 2, VoxelGrid.CHUNK_SIZE, 2):
				_checkerboard.set_voxel(Vector3i(x, y, z), brick)
	Log.info(
		"region=%s seed=%d chunks=%d voxel=%.2f m" % [REGION, SEED, _keys.size(), VOXEL_SIZE],
		CATEGORY
	)


func _measure_backend(native: bool) -> void:
	VoxelMesher.use_native = native
	Log.info("backend=%s" % VoxelMesher.backend_id(), CATEGORY)
	_measure_pairs("region chunk sweep", _sweep_chunks)
	_measure_pairs("sample chunk", _build_chunk.bind(_terrain, SAMPLE_CHUNK))
	_measure_pairs("checkerboard", _build_chunk.bind(_checkerboard, Vector3i.ZERO))
	_measure_pairs("assembled region", _build_region)


func _measure_pairs(label: String, build: Callable) -> void:
	build.call(false)
	build.call(true)
	var ratios: Array[float] = []
	for pair in PAIRS:
		var packed_first := pair % 2 == 1
		var first := _measure_usec(build, packed_first)
		var second := _measure_usec(build, not packed_first)
		var classic := second if packed_first else first
		var packed := first if packed_first else second
		var ratio := float(packed) / classic
		ratios.append(ratio)
		Log.info(
			(
				"%s pair %d %s: classic=%d us packed=%d us B/A=%.4f"
				% [label, pair + 1, "BA" if packed_first else "AB", classic, packed, ratio]
			),
			CATEGORY
		)
	ratios.sort()
	Log.info(
		(
			"%s B/A: median=%.4f range=%.4f–%.4f"
			% [label, ratios[PAIRS >> 1], ratios.front(), ratios.back()]
		),
		CATEGORY
	)


func _measure_usec(build: Callable, packed: bool) -> int:
	var started := Time.get_ticks_usec()
	build.call(packed)
	return Time.get_ticks_usec() - started


func _sweep_chunks(packed: bool) -> void:
	for key in _keys:
		_build_chunk(packed, _terrain, key)


func _build_chunk(packed: bool, grid: VoxelGrid, key: Vector3i) -> Dictionary:
	if packed:
		return PackedChunk.build(grid, _palette, key)
	return VoxelMesher.build_chunk_arrays(grid, _palette, key, VOXEL_SIZE, NATIVE_PADDING)


func _build_region(packed: bool) -> Dictionary:
	if not packed:
		return RegionMeshing.mesh_region(
			_terrain, _palette, REGION, _keys, REGION_CHUNKS, VOXEL_SIZE, NATIVE_PADDING
		)
	var chunks: Array[Dictionary] = []
	var table := PackedFloat32Array()
	for key in _keys:
		chunks.append(_build_chunk(true, _terrain, key))
		var origin := Vector3(key * VoxelGrid.CHUNK_SIZE) * VOXEL_SIZE
		table.append_array([origin.x, origin.y, origin.z, VOXEL_SIZE])
	return {"chunks": chunks, "table": table}
