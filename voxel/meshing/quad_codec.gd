@tool
class_name QuadCodec
extends RefCounted
## One voxel rectangle of a 32³ chunk as two little-endian 32-bit words.
## Word 0: x, y, z at bits 0, 5, 10; width - 1 and height - 1 at 15 and 20; face at 25; flip at 28.
## Word 1: palette column at bit 0; the four AO levels at bits 8, 10, 12 and 14. All other bits are zero.
## The face order is VoxelMesher.FACES, width runs along U_AXIS and height along V_AXIS.

const BYTE_SIZE := 8
const CHUNK := VoxelGrid.CHUNK_SIZE
const FACE_COUNT := 6
const MAX_COLUMN := 255
const AO_LEVELS := 4

## Per face direction (VoxelMesher.FACES order): which coordinate runs along u and v.
const U_AXIS: Array[int] = [2, 1, 0, 2, 1, 0]
const V_AXIS: Array[int] = [1, 2, 2, 0, 0, 1]

const RESERVED_WORD_0 := ~((1 << 29) - 1) & 0xFFFFFFFF
const RESERVED_WORD_1 := ~((1 << 16) - 1) & 0xFFFFFFFF


static func pack(
	cell: Vector3i, size: Vector2i, face: int, column: int, ao: PackedInt32Array, flip: bool
) -> PackedByteArray:
	if not _is_valid(cell, size, face, column, ao):
		return PackedByteArray()
	var word_0 := (
		cell.x | (cell.y << 5) | (cell.z << 10) | ((size.x - 1) << 15) | ((size.y - 1) << 20)
	)
	word_0 |= (face << 25) | ((1 if flip else 0) << 28)
	var word_1 := column | (ao[0] << 8) | (ao[1] << 10) | (ao[2] << 12) | (ao[3] << 14)
	var bytes := PackedByteArray()
	bytes.resize(BYTE_SIZE)
	bytes.encode_u32(0, word_0)
	bytes.encode_u32(4, word_1)
	return bytes


## Returns {cell, size, face, column, ao, flip}, or an empty Dictionary when the bytes break the layout.
static func unpack(bytes: PackedByteArray) -> Dictionary:
	if bytes.size() != BYTE_SIZE:
		return {}
	var word_0 := bytes.decode_u32(0)
	var word_1 := bytes.decode_u32(4)
	if (word_0 & RESERVED_WORD_0) != 0 or (word_1 & RESERVED_WORD_1) != 0:
		return {}
	var cell := Vector3i(word_0 & 31, (word_0 >> 5) & 31, (word_0 >> 10) & 31)
	var size := Vector2i(((word_0 >> 15) & 31) + 1, ((word_0 >> 20) & 31) + 1)
	var face := (word_0 >> 25) & 7
	var column := word_1 & 255
	var ao := PackedInt32Array(
		[(word_1 >> 8) & 3, (word_1 >> 10) & 3, (word_1 >> 12) & 3, (word_1 >> 14) & 3]
	)
	if not _is_valid(cell, size, face, column, ao):
		return {}
	return {
		"cell": cell,
		"size": size,
		"face": face,
		"column": column,
		"ao": ao,
		"flip": ((word_0 >> 28) & 1) == 1
	}


static func _is_valid(
	cell: Vector3i, size: Vector2i, face: int, column: int, ao: PackedInt32Array
) -> bool:
	if face < 0 or face >= FACE_COUNT or column < 1 or column > MAX_COLUMN:
		return false
	if not _is_cell_valid(cell) or size.x < 1 or size.y < 1:
		return false
	if cell[U_AXIS[face]] + size.x > CHUNK or cell[V_AXIS[face]] + size.y > CHUNK:
		return false
	return _are_ao_levels_valid(ao)


static func _is_cell_valid(cell: Vector3i) -> bool:
	for axis in 3:
		if cell[axis] < 0 or cell[axis] >= CHUNK:
			return false
	return true


static func _are_ao_levels_valid(ao: PackedInt32Array) -> bool:
	if ao.size() != 4:
		return false
	for level in ao:
		if level < 0 or level >= AO_LEVELS:
			return false
	return true
