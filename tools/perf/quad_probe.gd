extends SceneTree
## Measures both decoders on a local device without starting the game scene.

const SubmissionProbe = preload("res://tools/perf/quad_submission_probe.gd")
const CATEGORY := "QuadProbe"
const REGION := Vector2i(1, 3)
const REGION_CHUNKS := 8
const VOXEL_SIZE := 0.05
const SEED := 1
const PAIRS := 5
const DRAWS_PER_SAMPLE := 12
const DEPTH_TOLERANCE := 0.000001
const AO_TOLERANCE := 0.00001
const COLOR_TOLERANCE := 0.00001
const DECODER_MODE := "decoder"
const MODES := [DECODER_MODE, "single", "indirect", "paired", "draw-id-check"]


class Region:
	var grid := VoxelGrid.new()
	var chunks: Array[Vector3i]


class Diagnostics:
	var foreground := 0
	var silhouette := 0
	var materials := 0
	var directions := 0
	var max_depth := 0.0
	var max_ao := 0.0
	var min_ao := 1.0
	var face_mask := 0
	var columns: Dictionary[int, bool] = {}

	func compare(reference: Color, packed: Color) -> void:
		var reference_solid := reference.a >= 0.0
		var packed_solid := packed.a >= 0.0
		if reference_solid != packed_solid:
			silhouette += 1
		if not reference_solid or not packed_solid:
			return
		foreground += 1
		materials += int(reference.r != packed.r)
		directions += int(reference.g != packed.g)
		max_depth = maxf(max_depth, absf(reference.a - packed.a))
		max_ao = maxf(max_ao, absf(reference.b - packed.b))
		min_ao = minf(min_ao, reference.b)
		face_mask |= 1 << int(reference.g)
		columns[int(reference.r)] = true

	func passed() -> bool:
		return (
			foreground > 0
			and silhouette == 0
			and materials == 0
			and directions == 0
			and max_depth <= DEPTH_TOLERANCE
			and max_ao <= AO_TOLERANCE
		)


var _draw := QuadDraw.new()
var _palette := DefaultPalette.build()


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	Log.min_level = Log.Level.INFO
	var mode := _read_mode()
	var face_mask := _read_face_mask()
	if mode not in MODES or face_mask < 0:
		Log.error(
			"expected --mode=decoder|single|indirect|paired|draw-id-check and face mask 1–63",
			CATEGORY
		)
		quit(1)
		return
	var device: RenderingDevice
	if RenderingServer.get_rendering_device() != null:
		device = RenderingServer.create_local_rendering_device()
	if not QuadDraw.supports_indirect(device):
		Log.info("SKIP: no local RenderingDevice", CATEGORY)
		quit(0)
		return
	_log_device(device)
	var passed := _run_mode(device, mode, face_mask)
	device.free()
	if not passed:
		Log.error("FAIL: offscreen comparison did not complete", CATEGORY)
	quit(0 if passed else 1)


func _log_device(device: RenderingDevice) -> void:
	Log.info(
		(
			"%s / %s / %s, offscreen %s"
			% [
				device.get_device_name(),
				RenderingServer.get_current_rendering_method(),
				RenderingServer.get_current_rendering_driver_name(),
				QuadDraw.TARGET_SIZE
			]
		),
		CATEGORY
	)


func _run_mode(device: RenderingDevice, mode: String, face_mask: int) -> bool:
	if mode == "draw-id-check":
		return SubmissionProbe.new().check_draw_id(device, _palette)
	if mode != DECODER_MODE:
		var region := _build_region()
		return SubmissionProbe.new().run(
			device,
			_palette,
			region.grid,
			region.chunks,
			_build_region_view(),
			_build_light_view(),
			mode,
			face_mask
		)
	var passed := _draw.setup(device, _palette) and _run_comparison()
	_draw.release()
	_draw.release()
	return passed


static func _read_mode() -> String:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--mode="):
			return argument.trim_prefix("--mode=")
	return DECODER_MODE


static func _read_face_mask() -> int:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--face-mask="):
			var value := argument.trim_prefix("--face-mask=")
			return value.to_int() if value.is_valid_int() and value.to_int() in range(1, 64) else -1
	return 0x3f


func _run_comparison() -> bool:
	if not _check_cube() or not _check_saddle() or not _check_neighbours():
		return false
	var view := _build_region_view()
	var region := _build_region()
	if not _prepare(region.grid, region.chunks):
		return false
	_log_geometry()
	var result := _compare_diagnostics("river (1,3)", view)
	if result == null or not result.passed() or not _sees_water(result):
		return false
	if not _compare_color(view):
		return false
	return _measure_region(view)


func _check_cube() -> bool:
	var grid := VoxelGrid.new()
	grid.set_voxel(Vector3i.ZERO, _palette.id_of(&"meadow_light"))
	if not _prepare(grid, grid.chunk_keys()):
		return false
	var focus := Vector3.ONE * VOXEL_SIZE * 0.5
	var offset := Vector3(0.19, 0.17, 0.16)
	var positive := _compare_diagnostics("single cube (+X +Y +Z)", _make_view(focus, offset, 0.13))
	var negative := _compare_diagnostics("single cube (-X -Y -Z)", _make_view(focus, -offset, 0.13))
	return (
		positive != null
		and negative != null
		and positive.passed()
		and negative.passed()
		and positive.face_mask == 0x15
		and negative.face_mask == 0x2a
		and (positive.face_mask | negative.face_mask) == 0x3f
	)


func _check_saddle() -> bool:
	var grid := VoxelGrid.new()
	for z in range(2, 7):
		for x in range(2, 7):
			grid.set_voxel(Vector3i(x, 0, z), _palette.id_of(&"meadow_mid"))
	grid.set_voxel(Vector3i(3, 1, 3), _palette.id_of(&"stone_step"))
	grid.set_voxel(Vector3i(5, 1, 5), _palette.id_of(&"stone_step"))
	var view := _make_view(Vector3(4.5, 0.6, 4.5) * VOXEL_SIZE, Vector3(0.35, 0.53, 0.4), 0.37)
	if not _prepare(grid, grid.chunk_keys()):
		return false
	var normal := _draw.count_face_rectangles(0, 2, false)
	var flipped := _draw.count_face_rectangles(0, 2, true)
	Log.info("AO saddle top rectangles: normal=%d flipped=%d" % [normal, flipped], CATEGORY)
	var result := _compare_diagnostics("AO saddle", view)
	return (
		result != null
		and result.passed()
		and result.min_ao < 0.99
		and normal == 16
		and flipped == 3
	)


func _check_neighbours() -> bool:
	var grid := VoxelGrid.new()
	var boundary := VoxelGrid.CHUNK_SIZE
	for z in range(2, 7):
		for x in range(boundary - 3, boundary + 3):
			var material := &"meadow_light" if x < boundary else &"meadow_dark"
			grid.set_voxel(Vector3i(x, 0, z), _palette.id_of(material))
	var view := _make_view(Vector3(boundary, 0.6, 4.5) * VOXEL_SIZE, Vector3(0.35, 0.53, 0.4), 0.39)
	if not _prepare(grid, grid.chunk_keys()):
		return false
	var result := _compare_diagnostics("neighbouring chunks", view)
	return result != null and result.passed() and result.columns.size() == 2


func _build_region() -> Region:
	var params := OverworldParams.new()
	params.world_seed = SEED
	params.terrain_region_chunks = REGION_CHUNKS
	params.voxel_size = VOXEL_SIZE
	var size := REGION_CHUNKS * VoxelGrid.CHUNK_SIZE
	var area := Rect2i(REGION * size, Vector2i(size, size))
	var region := Region.new()
	# Match RegionBuild's one-voxel padding and ownership, keeping the grid for both draw paths.
	params.create_blueprint().build_terrain_region(region.grid, _palette, area.grow(1))
	var key := Vector3i(REGION.x, 0, REGION.y)
	region.chunks = RegionBuild.own_chunks(region.grid, key, REGION_CHUNKS)
	region.chunks.sort()
	Log.info(
		(
			"region=%s seed=%d chunks=%d voxel=%.2f m, summer"
			% [key, SEED, region.chunks.size(), VOXEL_SIZE]
		),
		CATEGORY
	)
	return region


func _prepare(grid: VoxelGrid, keys: Array[Vector3i]) -> bool:
	return (
		_draw.prepare(grid, _palette, keys, VOXEL_SIZE)
		and _draw.upload(false) >= 0
		and _draw.upload(true) >= 0
	)


func _build_region_view() -> Projection:
	var size := REGION_CHUNKS * VoxelGrid.CHUNK_SIZE * VOXEL_SIZE
	var center := (Vector2(REGION) + Vector2(0.5, 0.5)) * size
	return _make_view(Vector3(center.x, 0.8, center.y), Vector3(8.0, 17.0, 11.0), 17.0)


func _build_light_view() -> Projection:
	var size := REGION_CHUNKS * VoxelGrid.CHUNK_SIZE * VOXEL_SIZE
	var focus := (Vector2(REGION) + Vector2(0.25, 0.75)) * size
	return _make_view(Vector3(focus.x, 0.8, focus.y), Vector3(-9.0, 12.0, 3.0), 8.0)


func _make_view(focus: Vector3, offset: Vector3, height: float) -> Projection:
	var half_height := height * 0.5
	var half_width := half_height * float(QuadDraw.TARGET_SIZE.x) / QuadDraw.TARGET_SIZE.y
	var camera := Transform3D(Basis.IDENTITY, focus + offset).looking_at(focus)
	var projection := Projection.create_orthogonal(
		-half_width, half_width, -half_height, half_height, 0.01, offset.length() + height
	)
	return projection * Projection(camera.affine_inverse())


func _compare_diagnostics(label: String, view: Projection) -> Diagnostics:
	_draw.render(false, view, true)
	_draw.render(true, view, true)
	var reference := _draw.read_color(false)
	var packed := _draw.read_color(true)
	if reference == null or packed == null:
		return null
	var stats := Diagnostics.new()
	for y in reference.get_height():
		for x in reference.get_width():
			stats.compare(reference.get_pixel(x, y), packed.get_pixel(x, y))
	(
		Log
		. info(
			(
				"%s: pixels=%d silhouette=%d material=%d direction=%d depth_max=%.9f ao_max=%.9f ao_min=%.3f faces=0x%02x"
				% [
					label,
					stats.foreground,
					stats.silhouette,
					stats.materials,
					stats.directions,
					stats.max_depth,
					stats.max_ao,
					stats.min_ao,
					stats.face_mask
				]
			),
			CATEGORY
		)
	)
	return stats


func _sees_water(result: Diagnostics) -> bool:
	return (
		result.columns.has(_palette.id_of(&"water"))
		or result.columns.has(_palette.id_of(&"water_deep"))
	)


func _compare_color(view: Projection) -> bool:
	_draw.render(false, view, false)
	_draw.render(true, view, false)
	var reference := _draw.read_color(false)
	var packed := _draw.read_color(true)
	if reference == null or packed == null:
		return false
	var worst := 0.0
	for y in reference.get_height():
		for x in reference.get_width():
			worst = maxf(
				worst, _max_channel_error(reference.get_pixel(x, y) - packed.get_pixel(x, y))
			)
	Log.info("river (1,3) palette and cell hash: max RGBA error=%.9f" % worst, CATEGORY)
	return worst <= COLOR_TOLERANCE


func _max_channel_error(difference: Color) -> float:
	return maxf(
		maxf(absf(difference.r), absf(difference.g)), maxf(absf(difference.b), absf(difference.a))
	)


func _log_geometry() -> void:
	var reference := _draw.get_geometry_bytes(false)
	var packed := _draw.get_geometry_bytes(true)
	Log.info(
		(
			"rectangles: opaque=%d, emissive=%d, water=%d; geometry B expanded=%d packed=%d (%.4f×)"
			% [
				_draw.count_rectangles(0),
				_draw.count_rectangles(1),
				_draw.count_rectangles(2),
				reference,
				packed,
				float(packed) / reference
			]
		),
		CATEGORY
	)


func _measure_region(view: Projection) -> bool:
	if (
		_sample(false, view) == Vector2.ZERO
		or _sample(true, view) == Vector2.ZERO
		or _measure_clear_ms() <= 0.0
	):
		return false
	Log.info(
		(
			"discarded one warm-up per path and clear; each GPU sample averages %d passes"
			% DRAWS_PER_SAMPLE
		),
		CATEGORY
	)
	var upload_ratios: Array[float] = []
	var gpu_ratios: Array[float] = []
	var geometry_ratios: Array[float] = []
	for pair in PAIRS:
		var ratios := _measure_pair(pair, view)
		if ratios == Vector3.ZERO:
			return false
		upload_ratios.append(ratios.x)
		gpu_ratios.append(ratios.y)
		if ratios.z > 0.0:
			geometry_ratios.append(ratios.z)
	_log_ratios("upload", upload_ratios)
	_log_ratios("GPU total", gpu_ratios)
	if geometry_ratios.size() == PAIRS:
		_log_ratios("GPU geometry", geometry_ratios)
	else:
		Log.info("GPU geometry ratio unavailable: a total did not exceed the clear time", CATEGORY)
	return true


func _measure_pair(pair: int, view: Projection) -> Vector3:
	var packed_first := pair % 2 == 1
	var first := _sample(packed_first, view)
	var second := _sample(not packed_first, view)
	var clear := _measure_clear_ms()
	if first == Vector2.ZERO or second == Vector2.ZERO or clear <= 0.0:
		return Vector3.ZERO
	var reference := second if packed_first else first
	var packed := first if packed_first else second
	_log_pair(pair, packed_first, reference, packed)
	var geometry_ratio := _log_geometry_pair(pair, clear, reference.y, packed.y)
	return Vector3(packed.x / reference.x, packed.y / reference.y, geometry_ratio)


func _measure_clear_ms() -> float:
	var nanoseconds := _draw.measure_clear(DRAWS_PER_SAMPLE)
	if nanoseconds <= 0.0:
		Log.error("unavailable clear-only GPU timestamp", CATEGORY)
	return nanoseconds / 1000000.0


func _log_geometry_pair(pair: int, clear: float, reference: float, packed: float) -> float:
	var reference_geometry := reference - clear
	var packed_geometry := packed - clear
	var ratio := (
		packed_geometry / reference_geometry
		if minf(reference_geometry, packed_geometry) > 0.0
		else -1.0
	)
	var ratio_label := "%.4f×" % ratio if ratio > 0.0 else "unavailable"
	Log.info(
		(
			"pair %d: clear-only ms=%.6f; GPU geometry ms expanded=%.6f packed=%.6f (%s)"
			% [pair + 1, clear, reference_geometry, packed_geometry, ratio_label]
		),
		CATEGORY
	)
	return ratio


func _sample(packed: bool, view: Projection) -> Vector2:
	var upload := _draw.upload(packed)
	var gpu := _draw.measure_draw(packed, view, DRAWS_PER_SAMPLE)
	if upload <= 0 or gpu <= 0.0:
		Log.error(
			"unavailable measurement: upload=%d us, GPU timestamp delta=%.0f" % [upload, gpu],
			CATEGORY
		)
		return Vector2.ZERO
	# Vulkan's RenderingDevice timestamp values are in nanoseconds.
	return Vector2(upload / 1000.0, gpu / 1000000.0)


func _log_pair(pair: int, packed_first: bool, reference: Vector2, packed: Vector2) -> void:
	(
		Log
		. info(
			(
				"pair %d %s: upload ms expanded=%.3f packed=%.3f (%.4f×); GPU ms expanded=%.4f packed=%.4f (%.4f×)"
				% [
					pair + 1,
					"BA" if packed_first else "AB",
					reference.x,
					packed.x,
					packed.x / reference.x,
					reference.y,
					packed.y,
					packed.y / reference.y
				]
			),
			CATEGORY
		)
	)


func _log_ratios(metric: String, ratios: Array[float]) -> void:
	ratios.sort()
	Log.info(
		(
			"%s ratio packed/expanded: median=%.4f× range=%.4f–%.4f×"
			% [metric, ratios[PAIRS >> 1], ratios.front(), ratios.back()]
		),
		CATEGORY
	)
