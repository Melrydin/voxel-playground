@tool
class_name PackedChunk
extends RefCounted
## Opt-in chunk-local QuadCodec streams and the variations needed for CPU expansion.
## When requires_classic is true, the caller must use VoxelMesher for this chunk.


## Native-only; without the library the caller falls back to VoxelMesher (which warns once).
static func build(grid: VoxelGrid, palette: VoxelPalette, key: Vector3i) -> Dictionary:
	if (
		NativeExtension.is_loaded()
		and NativeExtension.has_native_method(VoxelMesher.NATIVE_CLASS, &"build_packed")
	):
		return _build_native(grid, palette, key)
	return classic_result()


static func _build_native(grid: VoxelGrid, palette: VoxelPalette, key: Vector3i) -> Dictionary:
	var chunk := grid.get_chunk(key)
	var padded := PackedByteArray() if chunk.is_empty() else VoxelMesher.build_padded(grid, key)
	var materials := VoxelMesher.PaletteTable.new(palette)
	var faces := VoxelMesher.make_face_table_copy()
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
			return classic_result()
	return data


static func classic_result() -> Dictionary:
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
	var faces := VoxelMesher.make_face_table_copy()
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
	var colors := (
		PackedColorArray([Color.WHITE, Color.WHITE, Color.WHITE, Color.WHITE])
		if white
		else corner_colors(faces.shades[face], faces.ao_curve, levels)
	)
	target.add_corners(
		QuadGeometry.corners_of(record), faces.normals[face], colors, uv, record.flip
	)


static func corner_colors(
	shade: float, ao_curve: PackedFloat32Array, levels: PackedInt32Array
) -> PackedColorArray:
	var colors := PackedColorArray()
	for level in levels:
		var factor := shade * ao_curve[level]
		colors.append(Color(factor, factor, factor))
	return colors
