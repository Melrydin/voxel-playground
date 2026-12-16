class_name QuadDraw
extends RefCounted
## Owns the offscreen comparison resources on a caller-owned local RenderingDevice.

const TARGET_SIZE := Vector2i(960, 540)
const REFERENCE_STRIDE := 24
const SURFACES: Array[StringName] = [&"opaque", &"emissive", &"water"]
const SHARED_INDICES := [0, 1, 2, 0, 2, 3]
const SHADER_PATH := "res://voxel/shaders/packed_quad.glsl"

const COLOR_FORMAT := RenderingDevice.DATA_FORMAT_R32G32B32A32_SFLOAT
const COLOR_USAGE := (
	RenderingDevice.TEXTURE_USAGE_COLOR_ATTACHMENT_BIT
	| RenderingDevice.TEXTURE_USAGE_CAN_COPY_FROM_BIT
)
const DEPTH_FORMAT := RenderingDevice.DATA_FORMAT_D32_SFLOAT
const DEPTH_USAGE := RenderingDevice.TEXTURE_USAGE_DEPTH_STENCIL_ATTACHMENT_BIT


class DrawPath:
	var color: RID
	var framebuffer: RID
	var shader: RID
	var palette_set: RID
	var pipeline: RID


class Batch:
	var surface: int
	var origin: Vector3
	var records: PackedByteArray
	var vertices: PackedByteArray
	var indices: PackedByteArray
	var packed_set: RID
	var packed_buffer: RID
	var vertex_buffer: RID
	var index_buffer: RID
	var vertex_array: RID
	var index_array: RID


var _device: RenderingDevice
var _shared_resources: Array[RID] = []
var _batch_resources: Array[RID] = []
var _batches: Array[Batch] = []
var _reference := DrawPath.new()
var _packed := DrawPath.new()
var _shared_index_array: RID
var _vertex_format: int
var _voxel_size: float


static func can_run(device: RenderingDevice) -> bool:
	return device != null


static func draw_count(records: PackedByteArray) -> int:
	@warning_ignore("integer_division")
	return records.size() / QuadCodec.BYTE_SIZE if records.size() % QuadCodec.BYTE_SIZE == 0 else 0


func setup(device: RenderingDevice, palette: VoxelPalette) -> bool:
	release()
	_device = device
	if not can_run(_device):
		return false
	var shader_file := load(SHADER_PATH) as RDShaderFile
	if shader_file == null:
		return false
	var palette_texture := _create_palette_texture(palette)
	var sampler := _keep_shared(_device.sampler_create(RDSamplerState.new()))
	if not palette_texture.is_valid() or not sampler.is_valid():
		return false
	var palette_binding := _make_uniform(
		RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE, [sampler, palette_texture]
	)
	_vertex_format = _create_vertex_format()
	return (
		_create_path(_reference, shader_file, &"expanded", palette_binding, _vertex_format)
		and _create_path(
			_packed, shader_file, &"packed", palette_binding, RenderingDevice.INVALID_ID
		)
		and _create_shared_indices()
	)


func prepare(
	grid: VoxelGrid, palette: VoxelPalette, keys: Array[Vector3i], voxel_size: float
) -> bool:
	_free_reverse(_batch_resources)
	_batches.clear()
	_voxel_size = voxel_size
	for key in keys:
		if not _append_chunk(grid, palette, key):
			return false
	_batches.sort_custom(
		func(left: Batch, right: Batch) -> bool: return left.surface < right.surface
	)
	return not _batches.is_empty()


## Allocation and descriptor setup happen in prepare(). This measures staging and completion of
## geometry buffer updates on the local device, including the dedicated submit and fence wait.
func upload(packed: bool) -> int:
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
	var path := _packed if packed else _reference
	_record_pass(path, packed, _build_pushes(view_projection, diagnostics))
	_submit_and_sync()


func measure_draw(packed: bool, view_projection: Projection, repetitions: int) -> float:
	var path := _packed if packed else _reference
	var pushes := _build_pushes(view_projection, false)
	_device.capture_timestamp("quad draw start")
	for _index in repetitions:
		_record_pass(path, packed, pushes)
	_device.capture_timestamp("quad draw end")
	_submit_and_sync()
	if _device.get_captured_timestamps_count() != 2:
		return -1.0
	var elapsed := (
		_device.get_captured_timestamp_gpu_time(1) - _device.get_captured_timestamp_gpu_time(0)
	)
	return float(elapsed) / repetitions if elapsed > 0 else -1.0


func read_color(packed: bool) -> Image:
	var path := _packed if packed else _reference
	var pixels := _device.texture_get_data(path.color, 0)
	if pixels.size() != TARGET_SIZE.x * TARGET_SIZE.y * 16:
		return null
	return Image.create_from_data(TARGET_SIZE.x, TARGET_SIZE.y, false, Image.FORMAT_RGBAF, pixels)


func count_rectangles(surface: int) -> int:
	var count := 0
	for batch in _batches:
		if batch.surface == surface:
			count += draw_count(batch.records)
	return count


func get_geometry_bytes(packed: bool) -> int:
	var total := SHARED_INDICES.size() * 2 if packed else 0
	for batch in _batches:
		total += batch.records.size() if packed else batch.vertices.size() + batch.indices.size()
	return total


func release() -> void:
	if _device == null:
		return
	_free_reverse(_batch_resources)
	_free_reverse(_shared_resources)
	_batches.clear()
	_device = null


func _create_path(
	path: DrawPath,
	file: RDShaderFile,
	version: StringName,
	palette_binding: RDUniform,
	vertex_format: int
) -> bool:
	var spirv := file.get_spirv(version)
	if (
		spirv == null
		or not spirv.compile_error_vertex.is_empty()
		or not spirv.compile_error_fragment.is_empty()
	):
		Log.error("unavailable shader version %s" % version, "QuadDraw")
		return false
	path.shader = _keep_shared(_device.shader_create_from_spirv(spirv))
	if not path.shader.is_valid() or not _create_target(path):
		return false
	path.palette_set = _keep_shared(_device.uniform_set_create([palette_binding], path.shader, 1))
	path.pipeline = _keep_shared(_create_pipeline(path, vertex_format))
	return path.palette_set.is_valid() and path.pipeline.is_valid()


func _create_target(path: DrawPath) -> bool:
	path.color = _keep_shared(_create_texture(TARGET_SIZE, COLOR_FORMAT, COLOR_USAGE))
	var depth := _keep_shared(_create_texture(TARGET_SIZE, DEPTH_FORMAT, DEPTH_USAGE))
	if not path.color.is_valid() or not depth.is_valid():
		return false
	path.framebuffer = _keep_shared(_device.framebuffer_create([path.color, depth]))
	return path.framebuffer.is_valid()


func _create_pipeline(path: DrawPath, vertex_format: int) -> RID:
	var raster := RDPipelineRasterizationState.new()
	raster.cull_mode = RenderingDevice.POLYGON_CULL_BACK
	raster.front_face = RenderingDevice.POLYGON_FRONT_FACE_CLOCKWISE
	var depth := RDPipelineDepthStencilState.new()
	depth.enable_depth_test = true
	depth.enable_depth_write = true
	depth.depth_compare_operator = RenderingDevice.COMPARE_OP_LESS
	var blend := RDPipelineColorBlendState.new()
	blend.attachments = [RDPipelineColorBlendStateAttachment.new()]
	return _device.render_pipeline_create(
		path.shader,
		_device.framebuffer_get_format(path.framebuffer),
		vertex_format,
		RenderingDevice.RENDER_PRIMITIVE_TRIANGLES,
		raster,
		RDPipelineMultisampleState.new(),
		depth,
		blend
	)


func _create_palette_texture(palette: VoxelPalette) -> RID:
	var image := SeasonPalette.build_image(palette)
	return _keep_shared(
		_create_texture(
			image.get_size(),
			COLOR_FORMAT,
			RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT,
			[image.get_data()]
		)
	)


func _create_texture(
	size: Vector2i,
	format: RenderingDevice.DataFormat,
	usage: int,
	data: Array[PackedByteArray] = []
) -> RID:
	var description := RDTextureFormat.new()
	description.width = size.x
	description.height = size.y
	description.format = format
	description.usage_bits = usage
	return _device.texture_create(description, RDTextureView.new(), data)


func _create_vertex_format() -> int:
	return (
		_device
		. vertex_format_create(
			[
				_make_attribute(0, RenderingDevice.DATA_FORMAT_R32G32B32_SFLOAT, 0),
				_make_attribute(1, RenderingDevice.DATA_FORMAT_R32_SFLOAT, 12),
				_make_attribute(2, RenderingDevice.DATA_FORMAT_R32G32_UINT, 16),
			]
		)
	)


func _make_attribute(
	location: int, format: RenderingDevice.DataFormat, offset: int
) -> RDVertexAttribute:
	var attribute := RDVertexAttribute.new()
	attribute.location = location
	attribute.binding = 0
	attribute.format = format
	attribute.offset = offset
	attribute.stride = REFERENCE_STRIDE
	return attribute


func _create_shared_indices() -> bool:
	var indices := PackedByteArray()
	indices.resize(SHARED_INDICES.size() * 2)
	for index in SHARED_INDICES.size():
		indices.encode_u16(index * 2, SHARED_INDICES[index])
	var buffer := _keep_shared(
		_device.index_buffer_create(
			SHARED_INDICES.size(), RenderingDevice.INDEX_BUFFER_FORMAT_UINT16, indices
		)
	)
	if not buffer.is_valid():
		return false
	_shared_index_array = _keep_shared(_device.index_array_create(buffer, 0, SHARED_INDICES.size()))
	return _shared_index_array.is_valid()


func _make_uniform(type: RenderingDevice.UniformType, ids: Array[RID]) -> RDUniform:
	var uniform := RDUniform.new()
	uniform.uniform_type = type
	for id in ids:
		uniform.add_id(id)
	return uniform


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
	var batch := Batch.new()
	batch.surface = surface
	batch.origin = origin
	batch.records = records
	batch.vertices = _encode_vertices(arrays, surface != 0)
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	batch.indices = indices.to_byte_array()
	if not _create_packed_batch(batch) or not _create_reference_batch(batch, indices.size()):
		return false
	_batches.append(batch)
	return true


func _encode_vertices(arrays: Array, white: bool) -> PackedByteArray:
	var positions: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var colors: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var materials: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var vertices := PackedByteArray()
	vertices.resize(positions.size() * REFERENCE_STRIDE)
	for index in positions.size():
		var offset := index * REFERENCE_STRIDE
		var position := positions[index]
		var face := _find_face(normals[index])
		var shade: float = 1.0 if white else VoxelMesher.FACES[face][3]
		vertices.encode_float(offset, position.x)
		vertices.encode_float(offset + 4, position.y)
		vertices.encode_float(offset + 8, position.z)
		vertices.encode_float(offset + 12, colors[index].r / shade)
		vertices.encode_u32(offset + 16, roundi(materials[index].y))
		vertices.encode_u32(offset + 20, face)
	return vertices


func _find_face(normal: Vector3) -> int:
	for index in VoxelMesher.FACES.size():
		if Vector3(VoxelMesher.FACES[index][0]) == normal:
			return index
	return -1


func _create_packed_batch(batch: Batch) -> bool:
	batch.packed_buffer = _keep_batch(_device.storage_buffer_create(batch.records.size()))
	if not batch.packed_buffer.is_valid():
		return false
	var binding := _make_uniform(RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER, [batch.packed_buffer])
	batch.packed_set = _keep_batch(_device.uniform_set_create([binding], _packed.shader, 0))
	return batch.packed_set.is_valid()


func _create_reference_batch(batch: Batch, index_count: int) -> bool:
	batch.vertex_buffer = _keep_batch(_device.vertex_buffer_create(batch.vertices.size()))
	batch.index_buffer = _keep_batch(
		_device.index_buffer_create(index_count, RenderingDevice.INDEX_BUFFER_FORMAT_UINT32)
	)
	if not batch.vertex_buffer.is_valid() or not batch.index_buffer.is_valid():
		return false
	batch.vertex_array = _keep_batch(
		_device.vertex_array_create(
			draw_count(batch.records) * 4, _vertex_format, [batch.vertex_buffer]
		)
	)
	batch.index_array = _keep_batch(_device.index_array_create(batch.index_buffer, 0, index_count))
	return batch.vertex_array.is_valid() and batch.index_array.is_valid()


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


func _record_pass(path: DrawPath, packed: bool, pushes: Array[PackedByteArray]) -> void:
	var draw_list := _device.draw_list_begin(
		path.framebuffer, RenderingDevice.DRAW_CLEAR_ALL, [Color(0, 0, 0, -1)], 1.0
	)
	_device.draw_list_bind_render_pipeline(draw_list, path.pipeline)
	_device.draw_list_bind_uniform_set(draw_list, path.palette_set, 1)
	if packed:
		_device.draw_list_bind_index_array(draw_list, _shared_index_array)
	for index in _batches.size():
		var push := pushes[index]
		_device.draw_list_set_push_constant(draw_list, push, push.size())
		_record_batch(draw_list, _batches[index], packed)
	_device.draw_list_end()


func _record_batch(draw_list: int, batch: Batch, packed: bool) -> void:
	if packed:
		_device.draw_list_bind_uniform_set(draw_list, batch.packed_set, 0)
		_device.draw_list_draw(draw_list, true, draw_count(batch.records))
	else:
		_device.draw_list_bind_vertex_array(draw_list, batch.vertex_array)
		_device.draw_list_bind_index_array(draw_list, batch.index_array)
		_device.draw_list_draw(draw_list, true, 1)


func _update_buffer(buffer: RID, bytes: PackedByteArray) -> Error:
	return _device.buffer_update(buffer, 0, bytes.size(), bytes)


func _submit_and_sync() -> void:
	_device.submit()
	_device.sync()


func _keep_shared(resource: RID) -> RID:
	if resource.is_valid():
		_shared_resources.append(resource)
	return resource


func _keep_batch(resource: RID) -> RID:
	if resource.is_valid():
		_batch_resources.append(resource)
	return resource


func _free_reverse(resources: Array[RID]) -> void:
	while not resources.is_empty():
		_device.free_rid(resources.pop_back())
