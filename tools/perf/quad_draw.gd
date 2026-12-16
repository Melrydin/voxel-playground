class_name QuadDraw
extends RefCounted
## Prepares and records the two offscreen comparison paths.

const DrawResources = preload("res://tools/perf/quad_draw_resources.gd")
const TARGET_SIZE := DrawResources.TARGET_SIZE
const SURFACES: Array[StringName] = [&"opaque", &"emissive", &"water"]

var _resources := DrawResources.new()
var _batches: Array[DrawResources.Batch] = []
var _palette: VoxelPalette
var _voxel_size: float


static func can_run(device: RenderingDevice) -> bool:
	return device != null


## Indexed indirect commands are available on a RenderingDevice.
## Multi-draw with distinct metadata additionally requires functional gl_DrawID.
static func supports_indirect(device: RenderingDevice) -> bool:
	return device != null


static func draw_count(records: PackedByteArray) -> int:
	@warning_ignore("integer_division")
	return records.size() / QuadCodec.BYTE_SIZE if records.size() % QuadCodec.BYTE_SIZE == 0 else 0


static func is_world_palette(palette: VoxelPalette) -> bool:
	return palette != null and palette.color_ids.is_empty()


func setup(device: RenderingDevice, palette: VoxelPalette) -> bool:
	release()
	if not can_run(device):
		return false
	if not is_world_palette(palette):
		Log.error("the GPU comparison requires a world palette", "QuadDraw")
		return false
	if not _resources.setup(device, palette):
		release()
		return false
	_palette = palette
	return true


func prepare(
	grid: VoxelGrid, palette: VoxelPalette, keys: Array[Vector3i], voxel_size: float
) -> bool:
	if _resources.device == null:
		Log.error("prepare requires a successful setup", "QuadDraw")
		return false
	_clear_batches()
	if palette != _palette or not is_world_palette(palette):
		Log.error("prepare requires the world palette used by setup", "QuadDraw")
		return false
	_voxel_size = voxel_size
	for key in keys:
		if not _append_chunk(grid, palette, key):
			_clear_batches()
			return false
	_batches.sort_custom(
		func(left: DrawResources.Batch, right: DrawResources.Batch) -> bool:
			return left.surface < right.surface
	)
	return not _batches.is_empty()


## Allocation and descriptor setup happen in prepare(). This measures staging and completion of
## geometry buffer updates on the local device, including the dedicated submit and fence wait.
func upload(packed: bool) -> int:
	if _resources.device == null:
		return -1
	var started := Time.get_ticks_usec()
	var result := OK
	for batch in _batches:
		if packed:
			result = _update_buffer(batch.packed_buffer, batch.records)
		else:
			result = _update_buffer(batch.vertex_buffer, batch.vertices)
			if result == OK:
				result = _update_buffer(batch.index_buffer, batch.indices)
		if result != OK:
			break
	_submit_and_sync()
	return Time.get_ticks_usec() - started if result == OK else -1


func render(packed: bool, view_projection: Projection, diagnostics: bool) -> void:
	if _resources.device == null or _batches.is_empty():
		return
	var path := _resources.packed if packed else _resources.reference
	_record_pass(path, packed, _build_pushes(view_projection, diagnostics))
	_submit_and_sync()


func measure_draw(packed: bool, view_projection: Projection, repetitions: int) -> float:
	if _resources.device == null or _batches.is_empty():
		return -1.0
	return _measure_passes(packed, _build_pushes(view_projection, false), repetitions)


func measure_clear(repetitions: int) -> float:
	if _resources.device == null:
		return -1.0
	return _measure_passes(false, [], repetitions)


func _measure_passes(packed: bool, pushes: Array[PackedByteArray], repetitions: int) -> float:
	if repetitions <= 0:
		return -1.0
	var path := _resources.packed if packed else _resources.reference
	_resources.device.capture_timestamp("quad pass start")
	for _index in repetitions:
		_record_pass(path, packed, pushes)
	_resources.device.capture_timestamp("quad pass end")
	_submit_and_sync()
	if _resources.device.get_captured_timestamps_count() != 2:
		return -1.0
	var elapsed := (
		_resources.device.get_captured_timestamp_gpu_time(1)
		- _resources.device.get_captured_timestamp_gpu_time(0)
	)
	return float(elapsed) / repetitions if elapsed > 0 else -1.0


func read_color(packed: bool) -> Image:
	if _resources.device == null:
		return null
	var path := _resources.packed if packed else _resources.reference
	var pixels := _resources.device.texture_get_data(path.color, 0)
	if pixels.size() != TARGET_SIZE.x * TARGET_SIZE.y * 16:
		return null
	return Image.create_from_data(TARGET_SIZE.x, TARGET_SIZE.y, false, Image.FORMAT_RGBAF, pixels)


func count_rectangles(surface: int) -> int:
	var count := 0
	for batch in _batches:
		if batch.surface == surface:
			count += draw_count(batch.records)
	return count


func count_face_rectangles(surface: int, face: int, flipped: bool) -> int:
	var count := 0
	for batch in _batches:
		if batch.surface != surface:
			continue
		for offset in range(0, batch.records.size(), QuadCodec.BYTE_SIZE):
			var record := QuadCodec.unpack(
				batch.records.slice(offset, offset + QuadCodec.BYTE_SIZE)
			)
			if record.face == face and record.flip == flipped:
				count += 1
	return count


func get_geometry_bytes(packed: bool) -> int:
	var total := DrawResources.SHARED_INDICES.size() * 2 if packed else 0
	for batch in _batches:
		total += batch.records.size() if packed else batch.vertices.size() + batch.indices.size()
	return total


func release() -> void:
	_resources.release()
	_batches.clear()
	_palette = null


func _clear_batches() -> void:
	_resources.release_batches()
	_batches.clear()


func _append_chunk(grid: VoxelGrid, palette: VoxelPalette, key: Vector3i) -> bool:
	var data := PackedChunk.build(grid, palette, key)
	# Keep the explicit reference positions in voxel units so both shaders scale identically.
	var expanded := PackedChunk.expand(data, 1.0)
	if expanded.is_empty():
		Log.error("could not expand packed chunk %s" % key, "QuadDraw")
		return false
	for surface in SURFACES.size():
		var records: PackedByteArray = data[SURFACES[surface]]
		if records.is_empty():
			continue
		var arrays: Array = expanded[SURFACES[surface]]
		var origin := Vector3(key * VoxelGrid.CHUNK_SIZE) * _voxel_size
		if not _append_batch(surface, origin, records, arrays):
			return false
	return true


func _append_batch(surface: int, origin: Vector3, records: PackedByteArray, arrays: Array) -> bool:
	var batch := DrawResources.Batch.new()
	batch.surface = surface
	batch.origin = origin
	batch.records = records
	batch.vertices = encode_reference_vertices(arrays, surface != 0)
	if batch.vertices.is_empty():
		return false
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	batch.indices = indices.to_byte_array()
	if not _resources.create_packed_batch(batch):
		return false
	if not _resources.create_reference_batch(batch, draw_count(records) * 4, indices.size()):
		return false
	_batches.append(batch)
	return true


static func encode_reference_vertices(arrays: Array, white: bool) -> PackedByteArray:
	var positions: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var colors: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var materials: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var vertices := PackedByteArray()
	vertices.resize(positions.size() * DrawResources.REFERENCE_STRIDE)
	for index in positions.size():
		var face := _find_face(normals[index])
		if face == -1:
			Log.error(
				"invalid reference face normal %s at vertex %d" % [normals[index], index],
				"QuadDraw"
			)
			return PackedByteArray()
		var shade: float = 1.0 if white else VoxelMesher.FACES[face][3]
		_encode_vertex(
			vertices,
			index,
			positions[index],
			colors[index].r / shade,
			roundi(materials[index].y),
			face
		)
	return vertices


static func _encode_vertex(
	vertices: PackedByteArray, index: int, position: Vector3, ao: float, column: int, face: int
) -> void:
	var offset := index * DrawResources.REFERENCE_STRIDE
	vertices.encode_float(offset, position.x)
	vertices.encode_float(offset + 4, position.y)
	vertices.encode_float(offset + 8, position.z)
	vertices.encode_float(offset + 12, ao)
	vertices.encode_u32(offset + 16, column)
	vertices.encode_u32(offset + 20, face)


static func _find_face(normal: Vector3) -> int:
	for index in VoxelMesher.FACES.size():
		if Vector3(VoxelMesher.FACES[index][0]) == normal:
			return index
	return -1


func _build_pushes(view_projection: Projection, diagnostics: bool) -> Array[PackedByteArray]:
	var matrix := PackedFloat32Array()
	for index in 4:
		var column: Vector4 = view_projection[index]
		matrix.append_array([column.x, column.y, column.z, column.w])
	var pushes: Array[PackedByteArray] = []
	for batch in _batches:
		var push := matrix.duplicate()
		push.append_array([batch.origin.x, batch.origin.y, batch.origin.z, _voxel_size])
		push.append_array(
			[float(batch.surface != 0), float(diagnostics), float(SeasonPalette.SUMMER), 0.0]
		)
		pushes.append(push.to_byte_array())
	return pushes


func _record_pass(
	path: DrawResources.DrawPath, packed: bool, pushes: Array[PackedByteArray]
) -> void:
	var draw_list := _resources.device.draw_list_begin(
		path.framebuffer, RenderingDevice.DRAW_CLEAR_ALL, [Color(0, 0, 0, -1)], 1.0
	)
	if not pushes.is_empty():
		_record_geometry(draw_list, path, packed, pushes)
	_resources.device.draw_list_end()


func _record_geometry(
	draw_list: int, path: DrawResources.DrawPath, packed: bool, pushes: Array[PackedByteArray]
) -> void:
	_resources.device.draw_list_bind_render_pipeline(draw_list, path.pipeline)
	_resources.device.draw_list_bind_uniform_set(draw_list, path.palette_set, 1)
	if packed:
		_resources.device.draw_list_bind_index_array(draw_list, _resources.shared_index_array)
	for index in _batches.size():
		var push := pushes[index]
		_resources.device.draw_list_set_push_constant(draw_list, push, push.size())
		_record_batch(draw_list, _batches[index], packed)


func _record_batch(draw_list: int, batch: DrawResources.Batch, packed: bool) -> void:
	if packed:
		_resources.device.draw_list_bind_uniform_set(draw_list, batch.packed_set, 0)
		_resources.device.draw_list_draw(draw_list, true, draw_count(batch.records))
	else:
		_resources.device.draw_list_bind_vertex_array(draw_list, batch.vertex_array)
		_resources.device.draw_list_bind_index_array(draw_list, batch.index_array)
		_resources.device.draw_list_draw(draw_list, true, 1)


func _update_buffer(buffer: RID, bytes: PackedByteArray) -> Error:
	return _resources.device.buffer_update(buffer, 0, bytes.size(), bytes)


func _submit_and_sync() -> void:
	_resources.device.submit()
	_resources.device.sync()
