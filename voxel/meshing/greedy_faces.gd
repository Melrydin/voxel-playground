@tool
class_name GreedyFaces
extends RefCounted
## Collects the faces of one chunk whose four corners share one AO level and joins equal
## neighbours into rectangles. One 32×32 mask per face direction and slice; a mask cell holds
## (id × 4 + AO level) + 1, so only faces of the same material and AO merge.

const SIZE := VoxelGrid.CHUNK_SIZE

## Per face direction (VoxelMesher.FACES order): which coordinate runs along u, v and the normal.
const U_AXIS: Array[int] = [2, 1, 0, 2, 1, 0]
const V_AXIS: Array[int] = [1, 2, 2, 0, 0, 1]
const NORMAL_AXIS: Array[int] = [0, 0, 1, 1, 2, 2]

var _masks: Dictionary[int, PackedInt32Array] = {}
# Own copies per chunk: worker threads reading shared const arrays fight over their counters.
var _u_axis := PackedInt32Array(U_AXIS)
var _v_axis := PackedInt32Array(V_AXIS)
var _normal_axis := PackedInt32Array(NORMAL_AXIS)


func add(face: int, local: Vector3i, id: int, ao_level: int) -> void:
	var slot := face * SIZE + local[_normal_axis[face]]
	if not _masks.has(slot):
		var mask := PackedInt32Array()
		mask.resize(SIZE * SIZE)
		_masks[slot] = mask
	_masks[slot][local[_u_axis[face]] + local[_v_axis[face]] * SIZE] = id * 4 + ao_level + 1


func flush(context: VoxelMesher.ChunkContext) -> void:
	for slot in _masks:
		_merge(context, slot / SIZE, slot % SIZE, _masks[slot])
	_masks.clear()


func _merge(
	context: VoxelMesher.ChunkContext, face: int, slice: int, mask: PackedInt32Array
) -> void:
	for v in SIZE:
		for u in SIZE:
			var key := mask[u + v * SIZE]
			if key == 0:
				continue
			var width := _run_width(mask, u, v, key)
			var height := _run_height(mask, u, v, width, key)
			for row in range(v, v + height):
				for column in range(u, u + width):
					mask[column + row * SIZE] = 0
			_emit(context, face, _local_of(face, slice, u, v), Vector2i(width, height), key - 1)


static func _run_width(mask: PackedInt32Array, u: int, v: int, key: int) -> int:
	var width := 1
	while u + width < SIZE and mask[u + width + v * SIZE] == key:
		width += 1
	return width


static func _run_height(mask: PackedInt32Array, u: int, v: int, width: int, key: int) -> int:
	var height := 1
	while v + height < SIZE:
		for column in range(u, u + width):
			if mask[column + (v + height) * SIZE] != key:
				return height
		height += 1
	return height


func _local_of(face: int, slice: int, u: int, v: int) -> Vector3i:
	var local := Vector3i.ZERO
	local[_normal_axis[face]] = slice
	local[_u_axis[face]] = u
	local[_v_axis[face]] = v
	return local


func _emit(
	context: VoxelMesher.ChunkContext, face: int, local: Vector3i, size: Vector2i, cell: int
) -> void:
	if context.packed != null:
		context.packed.add_rect(context.palette, face, local, size, cell)
		return
	var id := cell >> 2
	var color := Color.WHITE
	var target := context.emissive
	if context.palette.liquid[id] != 0:
		target = context.water
	elif context.palette.emissive[id] == 0:
		target = context.opaque
		var shade := context.faces.shades[face] * context.faces.ao_curve[cell & 3]
		color = Color(shade, shade, shade)
	var stretch_u := Vector3.ZERO
	stretch_u[_u_axis[face]] = size.x - 1
	var stretch_v := Vector3.ZERO
	stretch_v[_v_axis[face]] = size.y - 1
	target.add_rect(
		Vector3(local),
		context.faces,
		face,
		color,
		Vector2(context.palette.variations[id], context.palette.color_ids[id]),
		stretch_u,
		stretch_v
	)
