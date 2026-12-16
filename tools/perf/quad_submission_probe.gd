extends RefCounted

const Submission = preload("res://tools/perf/quad_submission.gd")
const CATEGORY := "QuadSubmission"
const CHUNK_COUNTS := [1, 16, 64]
const PAIRS := 5
const REPETITIONS := 64
const VOXEL_SIZE := 0.05

var _palette: VoxelPalette
var _direct := Submission.new()


func run(
	device: RenderingDevice,
	palette: VoxelPalette,
	grid: VoxelGrid,
	keys: Array[Vector3i],
	camera_view: Projection,
	light_view: Projection,
	selection: String,
	face_mask: int
) -> bool:
	_palette = palette
	var passed := (
		_direct.setup(device, palette, false)
		and (selection != "paired" or _check_draw_order(_direct, Submission.Mode.INDIRECT))
		and _benchmark(grid, keys, camera_view, light_view, selection, face_mask)
	)
	_direct.release()
	return passed


func check_draw_id(device: RenderingDevice, palette: VoxelPalette) -> bool:
	_palette = palette
	Log.info("gl_DrawID diagnostic: check graphics API validation as well as readback", CATEGORY)
	var multi := Submission.new()
	var passed := (
		_direct.setup(device, palette, false)
		and multi.setup(device, palette, true)
		and _check_draw_order(multi, Submission.Mode.MULTI_DRAW)
	)
	multi.release()
	_direct.release()
	return passed


func _check_draw_order(candidate: Submission, mode: Submission.Mode) -> bool:
	var grid := VoxelGrid.new()
	var boundary := VoxelGrid.CHUNK_SIZE
	for z in range(2, 7):
		for x in range(boundary - 3, boundary + 3):
			var material := &"meadow_light" if x < boundary else &"meadow_dark"
			grid.set_voxel(Vector3i(x, 0, z), _palette.id_of(material))
	var view := _make_fixture_view()
	var keys: Array[Vector3i] = [Vector3i.ZERO, Vector3i.RIGHT]
	var forward := _check_order(grid, keys, view, candidate, mode)
	keys.reverse()
	var reversed := _check_order(grid, keys, view, candidate, mode)
	return forward and reversed


func _make_fixture_view() -> Projection:
	var focus := Vector3(VoxelGrid.CHUNK_SIZE, 0.6, 4.5) * VOXEL_SIZE
	var camera := Transform3D(Basis.IDENTITY, focus + Vector3(0.35, 0.53, 0.4)).looking_at(focus)
	var projection := Projection.create_orthogonal(-0.35, 0.35, -0.2, 0.2, 0.01, 2.0)
	return projection * Projection(camera.affine_inverse())


func _check_order(
	grid: VoxelGrid,
	keys: Array[Vector3i],
	view: Projection,
	candidate: Submission,
	mode: Submission.Mode
) -> bool:
	if not _direct.prepare(grid, _palette, keys, view, VOXEL_SIZE):
		return false
	if not _direct.upload(Submission.Mode.SINGLE) or _direct.get_draw_count() != 2:
		return false
	var reference := _direct.render_image(Submission.Mode.SINGLE, view, true)
	var reference_color := _direct.render_image(Submission.Mode.SINGLE, view, false)
	if candidate != _direct and not candidate.prepare(grid, _palette, keys, view, VOXEL_SIZE):
		return false
	if not candidate.upload(mode) or candidate.get_draw_count() != 2:
		return false
	var actual := candidate.render_image(mode, view, true)
	var actual_color := candidate.render_image(mode, view, false)
	var color_equal := _same_image(reference_color, actual_color)
	var diagnostics_equal := _check_diagnostics(keys, mode, reference, actual)
	Log.info("order %s: palette colors equal=%s" % [keys, color_equal], CATEGORY)
	return diagnostics_equal and color_equal


func _check_diagnostics(
	keys: Array[Vector3i], mode: Submission.Mode, reference: Image, actual: Image
) -> bool:
	if reference == null or actual == null:
		return false
	var columns := _material_columns(reference)
	var equal := _same_image(reference, actual)
	var candidate_columns := _material_columns(actual)
	var draw_count := 2 if mode == Submission.Mode.MULTI_DRAW else 1
	(
		Log
		. info(
			(
				"order %s: %s draw_count=%d reference columns=%s candidate columns=%s diagnostics equal=%s"
				% [
					keys,
					Submission.Mode.keys()[mode],
					draw_count,
					columns,
					candidate_columns,
					equal
				]
			),
			CATEGORY
		)
	)
	return (
		equal
		and columns.has(_palette.id_of(&"meadow_light"))
		and columns.has(_palette.id_of(&"meadow_dark"))
	)


static func _same_image(left: Image, right: Image) -> bool:
	return left != null and right != null and left.get_data() == right.get_data()


static func _material_columns(image: Image) -> PackedInt32Array:
	var channels := image.get_data().to_float32_array()
	var columns := PackedInt32Array()
	for offset in range(0, channels.size(), 4):
		var column := int(channels[offset])
		if channels[offset + 3] >= 0.0 and not columns.has(column):
			columns.append(column)
	return columns


func _benchmark(
	grid: VoxelGrid,
	keys: Array[Vector3i],
	camera_view: Projection,
	light_view: Projection,
	selection: String,
	face_mask: int
) -> bool:
	var visible := Submission.select_visible_chunks(keys, camera_view, VOXEL_SIZE)
	var shadows := Submission.select_visible_chunks(keys, light_view, VOXEL_SIZE)
	Log.info(
		(
			"camera chunks=%d, independent light chunks=%d, lists equal=%s; face mask=0x%02x"
			% [visible.size(), shadows.size(), visible == shadows, face_mask]
		),
		CATEGORY
	)
	if visible.size() < CHUNK_COUNTS.back():
		return false
	for count: int in CHUNK_COUNTS:
		var subset := visible.slice(0, count)
		if not _direct.prepare(grid, _palette, subset, camera_view, VOXEL_SIZE, face_mask):
			return false
		if not _measure_count(count, camera_view, selection):
			return false
	return true


func _measure_count(count: int, view: Projection, selection: String) -> bool:
	if selection == "paired" and not _compare_region(view):
		return false
	Log.info(
		(
			"chunks=%d draws=%d upload_bytes single=%d indirect=%d peak_arena_bytes=%d"
			% [
				count,
				_direct.get_draw_count(),
				_direct.get_upload_bytes(Submission.Mode.SINGLE),
				_direct.get_upload_bytes(Submission.Mode.INDIRECT),
				_direct.get_arena_bytes()
			]
		),
		CATEGORY
	)
	match selection:
		"single":
			return _measure_one(Submission.Mode.SINGLE, view)
		"indirect":
			return _measure_one(Submission.Mode.INDIRECT, view)
		_:
			return _measure_pairs(view)


func _compare_region(view: Projection) -> bool:
	if not _direct.upload(Submission.Mode.SINGLE):
		return false
	var reference := _direct.render_image(Submission.Mode.SINGLE, view, false)
	if not _direct.upload(Submission.Mode.INDIRECT):
		return false
	var indirect := _direct.render_image(Submission.Mode.INDIRECT, view, false)
	var equal := _same_image(reference, indirect)
	Log.info("region color: single and explicit-index indirect equal=%s" % equal, CATEGORY)
	return equal


func _measure_one(mode: Submission.Mode, view: Projection) -> bool:
	if not _valid(_sample(mode, view)):
		return false
	for index in PAIRS:
		var sample := _sample(mode, view)
		if not _valid(sample):
			return false
		Log.info(
			(
				"sample %d %s: CPU us=%.4f GPU us=%.4f"
				% [index + 1, Submission.Mode.keys()[mode], sample.x, sample.y]
			),
			CATEGORY
		)
	return true


func _measure_pairs(view: Projection) -> bool:
	if (
		not _valid(_sample(Submission.Mode.SINGLE, view))
		or not _valid(_sample(Submission.Mode.INDIRECT, view))
	):
		return false
	var cpu: Array[float] = []
	var gpu: Array[float] = []
	for index in PAIRS:
		var ratio := _measure_pair(view, index)
		if not _valid(ratio):
			return false
		cpu.append(ratio.x)
		gpu.append(ratio.y)
	cpu.sort()
	gpu.sort()
	Log.info(
		(
			"indirect/single median CPU=%.4fx [%.4f, %.4f] GPU=%.4fx [%.4f, %.4f]"
			% [cpu[PAIRS >> 1], cpu.front(), cpu.back(), gpu[PAIRS >> 1], gpu.front(), gpu.back()]
		),
		CATEGORY
	)
	return true


func _measure_pair(view: Projection, index: int) -> Vector2:
	var indirect_first := index % 2 == 1
	var first := Submission.Mode.INDIRECT if indirect_first else Submission.Mode.SINGLE
	var second := Submission.Mode.SINGLE if indirect_first else Submission.Mode.INDIRECT
	var first_time := _sample(first, view)
	var second_time := _sample(second, view)
	if not _valid(first_time) or not _valid(second_time):
		return Vector2.ZERO
	var single := second_time if indirect_first else first_time
	var indirect := first_time if indirect_first else second_time
	var ratio := indirect / single
	Log.info(
		(
			"pair %d %s: CPU us=%.4f/%.4f (%.4fx) GPU us=%.4f/%.4f (%.4fx)"
			% [
				index + 1,
				"BA" if indirect_first else "AB",
				single.x,
				indirect.x,
				ratio.x,
				single.y,
				indirect.y,
				ratio.y
			]
		),
		CATEGORY
	)
	return ratio


func _sample(mode: Submission.Mode, view: Projection) -> Vector2:
	return _direct.measure(mode, view, REPETITIONS) if _direct.upload(mode) else Vector2.ZERO


static func _valid(sample: Vector2) -> bool:
	return sample.x > 0.0 and sample.y > 0.0
