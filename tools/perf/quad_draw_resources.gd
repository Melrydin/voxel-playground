extends RefCounted
## Owns the probe's GPU allocations on a caller-owned local RenderingDevice.

const TARGET_SIZE := Vector2i(960, 540)
const REFERENCE_STRIDE := 24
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

	func clear() -> void:
		color = RID()
		framebuffer = RID()
		shader = RID()
		palette_set = RID()
		pipeline = RID()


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


class ArenaBuffers:
	var records: RID
	var entries: RID
	var commands: RID
	var uniform_set: RID


var device: RenderingDevice
var reference := DrawPath.new()
var packed := DrawPath.new()
var shared_index_array: RID
var _vertex_format: int
var _shared_resources: Array[RID] = []
var _batch_resources: Array[RID] = []


func setup(rendering_device: RenderingDevice, palette: VoxelPalette) -> bool:
	device = rendering_device
	var shader_file := load(SHADER_PATH) as RDShaderFile
	if shader_file == null:
		Log.error("could not load shader %s" % SHADER_PATH, "QuadDraw")
		return false
	var palette_binding := _create_palette_binding(palette)
	if palette_binding == null:
		return false
	_vertex_format = _create_vertex_format()
	return (
		_create_path(reference, shader_file, &"expanded", palette_binding, _vertex_format)
		and _create_path(
			packed, shader_file, &"packed", palette_binding, RenderingDevice.INVALID_ID
		)
		and _create_shared_indices()
	)


func setup_arena(
	rendering_device: RenderingDevice, palette: VoxelPalette, version: StringName
) -> bool:
	device = rendering_device
	var shader_file := load(SHADER_PATH) as RDShaderFile
	if shader_file == null:
		return false
	var binding := _create_palette_binding(palette)
	if binding == null:
		return false
	return (
		_create_path(packed, shader_file, version, binding, RenderingDevice.INVALID_ID)
		and _create_shared_indices()
	)


func create_arena_buffers(record_bytes: int, draw_count: int) -> ArenaBuffers:
	var buffers := ArenaBuffers.new()
	buffers.records = _keep_batch(device.storage_buffer_create(record_bytes))
	buffers.entries = _keep_batch(
		device.storage_buffer_create(draw_count * QuadCommands.ENTRY_SIZE)
	)
	buffers.commands = _keep_batch(
		device.storage_buffer_create(
			draw_count * QuadCommands.COMMAND_SIZE,
			PackedByteArray(),
			RenderingDevice.STORAGE_BUFFER_USAGE_DISPATCH_INDIRECT
		)
	)
	if (
		not buffers.records.is_valid()
		or not buffers.entries.is_valid()
		or not buffers.commands.is_valid()
	):
		return null
	var records := _make_uniform(RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER, [buffers.records])
	var entries := _make_uniform(RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER, [buffers.entries])
	entries.binding = 1
	buffers.uniform_set = _keep_batch(
		device.uniform_set_create([records, entries], packed.shader, 0)
	)
	return buffers if buffers.uniform_set.is_valid() else null


func release_batches() -> void:
	_free_reverse(_batch_resources)


func release() -> void:
	if device == null:
		return
	release_batches()
	_free_reverse(_shared_resources)
	reference.clear()
	packed.clear()
	shared_index_array = RID()
	device = null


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
	path.shader = _keep_shared(device.shader_create_from_spirv(spirv))
	if not path.shader.is_valid() or not _create_target(path):
		return false
	path.palette_set = _keep_shared(device.uniform_set_create([palette_binding], path.shader, 1))
	path.pipeline = _keep_shared(_create_pipeline(path, vertex_format))
	return path.palette_set.is_valid() and path.pipeline.is_valid()


func _create_target(path: DrawPath) -> bool:
	path.color = _keep_shared(_create_texture(TARGET_SIZE, COLOR_FORMAT, COLOR_USAGE))
	var depth := _keep_shared(_create_texture(TARGET_SIZE, DEPTH_FORMAT, DEPTH_USAGE))
	if not path.color.is_valid() or not depth.is_valid():
		return false
	path.framebuffer = _keep_shared(device.framebuffer_create([path.color, depth]))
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
	return device.render_pipeline_create(
		path.shader,
		device.framebuffer_get_format(path.framebuffer),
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


func _create_palette_binding(palette: VoxelPalette) -> RDUniform:
	var texture := _create_palette_texture(palette)
	var sampler := _keep_shared(device.sampler_create(RDSamplerState.new()))
	if not texture.is_valid() or not sampler.is_valid():
		return null
	return _make_uniform(RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE, [sampler, texture])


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
	return device.texture_create(description, RDTextureView.new(), data)


func _create_vertex_format() -> int:
	return (
		device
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
		device.index_buffer_create(
			SHARED_INDICES.size(), RenderingDevice.INDEX_BUFFER_FORMAT_UINT16, indices
		)
	)
	if not buffer.is_valid():
		return false
	shared_index_array = _keep_shared(device.index_array_create(buffer, 0, SHARED_INDICES.size()))
	return shared_index_array.is_valid()


func _make_uniform(type: RenderingDevice.UniformType, ids: Array[RID]) -> RDUniform:
	var uniform := RDUniform.new()
	uniform.uniform_type = type
	for id in ids:
		uniform.add_id(id)
	return uniform


func create_packed_batch(batch: Batch) -> bool:
	batch.packed_buffer = _keep_batch(device.storage_buffer_create(batch.records.size()))
	if not batch.packed_buffer.is_valid():
		return false
	var binding := _make_uniform(RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER, [batch.packed_buffer])
	batch.packed_set = _keep_batch(device.uniform_set_create([binding], packed.shader, 0))
	return batch.packed_set.is_valid()


func create_reference_batch(batch: Batch, vertex_count: int, index_count: int) -> bool:
	batch.vertex_buffer = _keep_batch(device.vertex_buffer_create(batch.vertices.size()))
	batch.index_buffer = _keep_batch(
		device.index_buffer_create(index_count, RenderingDevice.INDEX_BUFFER_FORMAT_UINT32)
	)
	if not batch.vertex_buffer.is_valid() or not batch.index_buffer.is_valid():
		return false
	batch.vertex_array = _keep_batch(
		device.vertex_array_create(vertex_count, _vertex_format, [batch.vertex_buffer])
	)
	batch.index_array = _keep_batch(device.index_array_create(batch.index_buffer, 0, index_count))
	return batch.vertex_array.is_valid() and batch.index_array.is_valid()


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
		device.free_rid(resources.pop_back())
