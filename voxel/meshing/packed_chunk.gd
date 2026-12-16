@tool
class_name PackedChunk
extends RefCounted
## Opt-in chunk-local QuadCodec streams and the variations needed for CPU expansion.
## When requires_classic is true, the caller must use VoxelMesher for this chunk.

var _opaque := PackedByteArray()
var _emissive := PackedByteArray()
var _water := PackedByteArray()
var _variations: Dictionary[int, float] = {}
var _requires_classic := false


static func build(grid: VoxelGrid, palette: VoxelPalette, key: Vector3i) -> Dictionary:
	if (
		VoxelMesher.is_native_enabled()
		and ClassDB.class_has_method(VoxelMesher.NATIVE_CLASS, &"build_packed")
	):
		return _build_native(grid, palette, key)
	return build_gdscript(grid, palette, key)


static func build_gdscript(grid: VoxelGrid, palette: VoxelPalette, key: Vector3i) -> Dictionary:
	var output := PackedChunk.new()
	var chunk := grid.get_chunk(key)
	if not chunk.is_empty():
		var context := VoxelMesher.ChunkContext.new(output)
		context.palette = VoxelMesher.PaletteTable.new(palette)
		context.faces = VoxelMesher._face_table.duplicate_for_thread()
		context.padded = VoxelMesher.build_padded(grid, key)
		VoxelMesher._mesh_chunk(context, chunk)
		context.greedy.flush(context)
	return output._finish()


static func _build_native(grid: VoxelGrid, palette: VoxelPalette, key: Vector3i) -> Dictionary:
	var chunk := grid.get_chunk(key)
	var padded := PackedByteArray() if chunk.is_empty() else VoxelMesher.build_padded(grid, key)
	var materials := VoxelMesher.PaletteTable.new(palette)
	var faces := VoxelMesher._face_table.duplicate_for_thread()
	var data: Dictionary = ClassDB.class_call_static(
		VoxelMesher.NATIVE_CLASS,
		&"build_packed",
		padded,
		chunk,
		materials.to_dictionaries(),
		faces.to_dictionaries()
	)
	return normalize_native_result(data)


static func normalize_native_result(data: Dictionary) -> Dictionary:
	for key in ["opaque", "emissive", "water", "variations", "requires_classic"]:
		if not data.has(key):
			Log.warn("native packed build failed, using the classic mesher", "PackedChunk")
			return _classic_result()
	return data


func add_quad(
	palette: VoxelMesher.PaletteTable,
	face: int,
	local: Vector3i,
	id: int,
	levels: PackedInt32Array,
	flip: bool
) -> void:
	_add_record(palette, face, local, Vector2i.ONE, id, levels, flip)


func add_rect(
	palette: VoxelMesher.PaletteTable, face: int, local: Vector3i, size: Vector2i, cell: int
) -> void:
	var level := cell & 3
	_add_record(
		palette, face, local, size, cell >> 2, PackedInt32Array([level, level, level, level]), false
	)


func _add_record(
	palette: VoxelMesher.PaletteTable,
	face: int,
	local: Vector3i,
	size: Vector2i,
	id: int,
	levels: PackedInt32Array,
	flip: bool
) -> void:
	if _requires_classic:
		return
	var column := palette.color_ids[id]
	var variation := palette.variations[id]
	if _variations.has(column) and _variations[column] != variation:
		_requires_classic = true
		return
	var bytes := QuadCodec.pack(local, size, face, column, levels, flip)
	if bytes.is_empty():
		_requires_classic = true
		return
	_variations[column] = variation
	if palette.liquid[id] != 0:
		_water.append_array(bytes)
	elif palette.emissive[id] != 0:
		_emissive.append_array(bytes)
	else:
		_opaque.append_array(bytes)


func _finish() -> Dictionary:
	if _requires_classic:
		return _classic_result()
	return {
		"opaque": _opaque,
		"emissive": _emissive,
		"water": _water,
		"variations": _variations,
		"requires_classic": false,
	}


static func _classic_result() -> Dictionary:
	return {
		"opaque": PackedByteArray(),
		"emissive": PackedByteArray(),
		"water": PackedByteArray(),
		"variations": {},
		"requires_classic": true,
	}


static func expand(data: Dictionary, voxel_size: float) -> Dictionary:
	if data.get("requires_classic", true):
		return {}
	var faces := VoxelMesher._face_table.duplicate_for_thread()
	var variations: Dictionary = data.variations
	var result := {}
	for name in ["opaque", "emissive", "water"]:
		var arrays: Variant = _expand_surface(
			data[name], faces, variations, voxel_size, name != "opaque"
		)
		if arrays == null:
			return {}
		result[name] = arrays
	return result


static func _expand_surface(
	bytes: PackedByteArray,
	faces: VoxelMesher.FaceTable,
	variations: Dictionary,
	voxel_size: float,
	white: bool
) -> Variant:
	var target := VoxelMeshArrays.SurfaceBuilder.new()
	for offset in range(0, bytes.size(), QuadCodec.BYTE_SIZE):
		var record := QuadCodec.unpack(bytes.slice(offset, offset + QuadCodec.BYTE_SIZE))
		if record.is_empty():
			Log.error("malformed packed record at byte %d" % offset, "PackedChunk")
			return null
		_expand_record(
			target, faces, record, Vector2(variations[record.column], record.column), white
		)
	return VoxelMeshArrays.scaled(target, voxel_size)


static func _expand_record(
	target: VoxelMeshArrays.SurfaceBuilder,
	faces: VoxelMesher.FaceTable,
	record: Dictionary,
	uv: Vector2,
	white: bool
) -> void:
	var face: int = record.face
	var levels: PackedInt32Array = record.ao
	var base := Vector3(record.cell)
	if not white and levels.count(levels[0]) != 4:
		var colors := VoxelMesher._corner_colors(faces.shades[face], faces, levels)
		target.add_quad(base, faces.corners, face, faces.normals[face], colors, uv, record.flip)
		return
	var shade := 1.0 if white else faces.shades[face] * faces.ao_curve[levels[0]]
	var stretch_u := Vector3.ZERO
	stretch_u[GreedyFaces.U_AXIS[face]] = record.size.x - 1
	var stretch_v := Vector3.ZERO
	stretch_v[GreedyFaces.V_AXIS[face]] = record.size.y - 1
	target.add_rect(base, faces, face, Color(shade, shade, shade), uv, stretch_u, stretch_v)
