extends RefCounted
## Compares submission methods on a synchronized local device with one shared record buffer.

enum Mode { SINGLE, INDIRECT, MULTI_DRAW }

const DrawResources = preload("res://tools/perf/quad_draw_resources.gd")
const ALL_FACES := 0x3f


class Batch:
	var surface: int
	var origin: Vector3
	var records: PackedByteArray
	var ordinal: int
	var offset := -1
	var count: int


var _resources := DrawResources.new()
var _device: RenderingDevice
var _buffers: DrawResources.ArenaBuffers
var _arena: QuadArena
var _batches: Array[Batch] = []
var _groups: Array[Vector2i] = []
var _entries := PackedByteArray()
var _commands := PackedByteArray()
var _used_records := 0
var _completed_frame := 0
var _voxel_size: float


func setup(device: RenderingDevice, palette: VoxelPalette, draw_id_check: bool) -> bool:
	_device = device
	var version := &"multi_draw" if draw_id_check else &"arena"
	return _resources.setup_arena(device, palette, version)


func prepare(
	grid: VoxelGrid,
	palette: VoxelPalette,
	keys: Array[Vector3i],
	view: Projection,
	voxel_size: float,
	face_mask: int = ALL_FACES
) -> bool:
	_release_batches()
	_voxel_size = voxel_size
	var visible := select_visible_chunks(keys, view, voxel_size)
	if not _build_batches(grid, palette, visible, face_mask) or _used_records == 0:
		return false
	_buffers = _resources.create_arena_buffers(get_arena_bytes(), _batches.size())
	return _buffers != null and _encode_lists()


static func select_visible_chunks(
	keys: Array[Vector3i], view: Projection, voxel_size: float
) -> Array[Vector3i]:
	var visible: Array[Vector3i] = []
	var size := VoxelGrid.CHUNK_SIZE * voxel_size
	for key in keys:
		if _intersects_clip_volume(Vector3(key) * size, size, view):
			visible.append(key)
	return visible


static func _intersects_clip_volume(origin: Vector3, size: float, view: Projection) -> bool:
	# A chunk is outside if every corner lies beyond the same clip plane.
	var common_planes := ALL_FACES
	for corner in 8:
		var point := origin + Vector3(corner & 1, (corner >> 1) & 1, (corner >> 2) & 1) * size
		common_planes &= _outside_planes(view * Vector4(point.x, point.y, point.z, 1.0))
	return common_planes == 0


static func _outside_planes(point: Vector4) -> int:
	return (
		int(point.x < -point.w)
		| int(point.x > point.w) << 1
		| int(point.y < -point.w) << 2
		| int(point.y > point.w) << 3
		| int(point.z < -point.w) << 4
		| int(point.z > point.w) << 5
	)


func _build_batches(
	grid: VoxelGrid, palette: VoxelPalette, keys: Array[Vector3i], face_mask: int
) -> bool:
	for key in keys:
		var data := PackedChunk.build(grid, palette, key)
		if data.requires_classic:
			return false
		var origin := Vector3(key * VoxelGrid.CHUNK_SIZE) * _voxel_size
		for surface in QuadDraw.SURFACES.size():
			var records := filter_faces(data[QuadDraw.SURFACES[surface]], face_mask)
			if not records.is_empty():
				_append_batch(surface, origin, records)
	_batches.sort_custom(_comes_before)
	return true


static func _comes_before(left: Batch, right: Batch) -> bool:
	return (
		left.ordinal < right.ordinal
		if left.surface == right.surface
		else left.surface < right.surface
	)


static func filter_faces(records: PackedByteArray, face_mask: int) -> PackedByteArray:
	if face_mask == ALL_FACES:
		return records
	var visible := PackedByteArray()
	for offset in range(0, records.size(), QuadCommands.RECORD_SIZE):
		var face := (records.decode_u32(offset) >> 25) & 7
		if face_mask & (1 << face):
			visible.append_array(records.slice(offset, offset + QuadCommands.RECORD_SIZE))
	return visible


func _append_batch(surface: int, origin: Vector3, records: PackedByteArray) -> void:
	var batch := Batch.new()
	batch.surface = surface
	batch.origin = origin
	batch.records = records
	batch.ordinal = _batches.size()
	batch.count = QuadDraw.draw_count(records)
	_used_records += batch.count
	_batches.append(batch)


func _encode_lists() -> bool:
	_arena = QuadArena.new(_used_records)
	for index in _batches.size():
		var batch := _batches[index]
		batch.offset = _arena.reserve(batch.count)
		if batch.offset < 0:
			return false
		_entries.append_array(
			QuadCommands.entry(batch.origin, _voxel_size, batch.offset, 0, int(batch.surface != 0))
		)
		_commands.append_array(QuadCommands.indexed(batch.count))
		if index == 0 or batch.surface != _batches[index - 1].surface:
			_groups.append(Vector2i(index, 0))
		_groups[-1].y += 1
	return true


func upload(mode: Mode) -> bool:
	var status := _upload_data(mode)
	_sync_local()
	return status == OK


func _upload_data(mode: Mode) -> Error:
	for batch in _batches:
		var offset := QuadCommands.record_byte_offset(batch.offset)
		var status := _device.buffer_update(
			_buffers.records, offset, batch.records.size(), batch.records
		)
		if status != OK:
			return status
	var result := _device.buffer_update(_buffers.entries, 0, _entries.size(), _entries)
	if result == OK and mode != Mode.SINGLE:
		result = _device.buffer_update(_buffers.commands, 0, _commands.size(), _commands)
	return result


func measure(mode: Mode, view: Projection, repetitions: int) -> Vector2:
	var pushes := _build_pushes(view, false)
	_device.capture_timestamp("quad submission start")
	var started := Time.get_ticks_usec()
	for _iteration in repetitions:
		_record_pass(mode, pushes)
	var cpu_usec := float(Time.get_ticks_usec() - started)
	_device.capture_timestamp("quad submission end")
	_sync_local()
	if _device.get_captured_timestamps_count() != 2:
		return Vector2.ZERO
	var gpu_nsec := (
		_device.get_captured_timestamp_gpu_time(1) - _device.get_captured_timestamp_gpu_time(0)
	)
	return Vector2(cpu_usec, gpu_nsec / 1000.0) / repetitions


func render_image(mode: Mode, view: Projection, diagnostics: bool) -> Image:
	_record_pass(mode, _build_pushes(view, diagnostics))
	_sync_local()
	var size := DrawResources.TARGET_SIZE
	var data := _device.texture_get_data(_resources.packed.color, 0)
	if data.size() != size.x * size.y * 16:
		return null
	return Image.create_from_data(size.x, size.y, false, Image.FORMAT_RGBAF, data)


func _build_pushes(view: Projection, diagnostics: bool) -> Array[PackedByteArray]:
	var matrix := PackedFloat32Array()
	for index in 4:
		var column: Vector4 = view[index]
		matrix.append_array([column.x, column.y, column.z, column.w])
	matrix.append_array(
		[0.0, 0.0, 0.0, 0.0, 0.0, float(diagnostics), float(SeasonPalette.SUMMER), 0.0]
	)
	var pushes: Array[PackedByteArray] = []
	for index in _batches.size():
		var push := matrix.to_byte_array()
		push.encode_u32(64, index)
		pushes.append(push)
	return pushes


func _record_pass(mode: Mode, pushes: Array[PackedByteArray]) -> void:
	var path := _resources.packed
	var list := _device.draw_list_begin(
		path.framebuffer, RenderingDevice.DRAW_CLEAR_ALL, [Color(0, 0, 0, -1)], 1.0
	)
	_device.draw_list_bind_render_pipeline(list, path.pipeline)
	_device.draw_list_bind_uniform_set(list, _buffers.uniform_set, 0)
	_device.draw_list_bind_uniform_set(list, path.palette_set, 1)
	_device.draw_list_bind_index_array(list, _resources.shared_index_array)
	if mode == Mode.MULTI_DRAW:
		for group in _groups:
			_record_indirect(list, group.x, group.y, pushes[group.x])
	else:
		for index in _batches.size():
			if mode == Mode.INDIRECT:
				_record_indirect(list, index, 1, pushes[index])
			else:
				var push := pushes[index]
				_device.draw_list_set_push_constant(list, push, push.size())
				_device.draw_list_draw(list, true, _batches[index].count)
	_device.draw_list_end()


func _record_indirect(list: int, first: int, count: int, push: PackedByteArray) -> void:
	_device.draw_list_set_push_constant(list, push, push.size())
	var stride := QuadCommands.COMMAND_SIZE
	_device.draw_list_draw_indirect(list, true, _buffers.commands, first * stride, count, stride)


func _sync_local() -> void:
	_device.submit()
	_device.sync()
	_completed_frame += 1


func get_upload_bytes(mode: Mode) -> int:
	return get_arena_bytes() + _entries.size() + (_commands.size() if mode != Mode.SINGLE else 0)


func get_arena_bytes() -> int:
	return QuadCommands.record_byte_offset(_used_records)


func get_draw_count() -> int:
	return _batches.size()


func get_call_count(mode: Mode) -> int:
	return _groups.size() if mode == Mode.MULTI_DRAW else _batches.size()


func release() -> void:
	_release_batches()
	_resources.release()


func _release_batches() -> void:
	if _arena != null:
		for batch in _batches:
			if batch.offset >= 0:
				_arena.release_after(batch.offset, _completed_frame)
		_arena.collect(_completed_frame)
	_arena = null
	_buffers = null
	_resources.release_batches()
	_batches.clear()
	_groups.clear()
	_entries.clear()
	_commands.clear()
	_used_records = 0
