@tool
class_name PackedChunkEmitter
extends RefCounted
## Accumulates chunk-local rectangles at the classic mesher's emission points.

var _opaque := PackedByteArray()
var _emissive := PackedByteArray()
var _water := PackedByteArray()
var _variations: Dictionary[int, float] = {}
var _requires_classic := false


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


func finish() -> Dictionary:
	if _requires_classic:
		return make_classic_result()
	return {
		"opaque": _opaque,
		"emissive": _emissive,
		"water": _water,
		"variations": _variations,
		"requires_classic": false,
	}


static func make_classic_result() -> Dictionary:
	return {
		"opaque": PackedByteArray(),
		"emissive": PackedByteArray(),
		"water": PackedByteArray(),
		"variations": {},
		"requires_classic": true,
	}
