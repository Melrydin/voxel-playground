class_name QuadCommands
extends RefCounted
## Byte encodings for the indirect experiment: indexed draw commands and per-draw SSBO entries.

const INDICES_PER_QUAD := 6
const COMMAND_SIZE := 20
const RECORD_SIZE := 8
## vec4(origin, scale) followed by uvec4(base index, direction, flags, 0).
const ENTRY_SIZE := 32


## One VkDrawIndexedIndirectCommand: index count, instance count, first index, vertex offset, first instance.
## The instance count is the rectangle count, as the shader expands one rectangle per instance.
static func indexed(count: int) -> PackedByteArray:
	var bytes := PackedByteArray()
	if count <= 0:
		return bytes
	bytes.resize(COMMAND_SIZE)
	bytes.encode_u32(0, INDICES_PER_QUAD)
	bytes.encode_u32(4, count)
	return bytes


## The packed SSBO holds one 8-byte record per rectangle, so a block's base is its arena offset in records.
static func record_index(base: int, local_instance: int) -> int:
	return base + local_instance


static func record_byte_offset(arena_offset: int) -> int:
	return arena_offset * RECORD_SIZE


static func visible_ids(
	ids: PackedInt32Array, masks: PackedInt32Array, face: int
) -> PackedInt32Array:
	var visible := PackedInt32Array()
	if ids.size() != masks.size() or face < 0 or face >= VoxelMesher.FACES.size():
		return visible
	var bit := 1 << face
	for index in ids.size():
		if masks[index] & bit:
			visible.append(ids[index])
	return visible


static func entry(
	origin: Vector3, scale: float, base: int, direction: int, flags: int
) -> PackedByteArray:
	var bytes := PackedByteArray()
	bytes.resize(ENTRY_SIZE)
	bytes.encode_float(0, origin.x)
	bytes.encode_float(4, origin.y)
	bytes.encode_float(8, origin.z)
	bytes.encode_float(12, scale)
	bytes.encode_u32(16, base)
	bytes.encode_u32(20, direction)
	bytes.encode_u32(24, flags)
	return bytes
