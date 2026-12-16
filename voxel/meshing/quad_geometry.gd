@tool
class_name QuadGeometry
extends RefCounted
## Rebuilds the four corners of a packed rectangle the way PackedChunk.expand lays them out, so the
## GPU shader and the CPU reference can be checked against one another.
## Corners are chunk-local and in voxels; scaling to metres happens after decoding.

const NORMAL_ORDER := [0, 1, 2, 0, 2, 3]
const FLIPPED_ORDER := [1, 2, 3, 1, 3, 0]


## The corner index of each of the six vertices of a rectangle. Flipping shifts the diagonal by
## one corner; each corner keeps its own AO level, so the AO turns with the corners.
static func corner_order(flip: bool) -> PackedInt32Array:
	return PackedInt32Array(FLIPPED_ORDER if flip else NORMAL_ORDER)


## Returns the four corners in VoxelMesher.CORNER_SIGNS order, or an empty array for invalid bytes.
static func corners(bytes: PackedByteArray) -> PackedVector3Array:
	var record := QuadCodec.unpack(bytes)
	if record.is_empty():
		return PackedVector3Array()
	return corners_of(record)


## The same corners for a record that QuadCodec.unpack already decoded.
static func corners_of(record: Dictionary) -> PackedVector3Array:
	var face: int = record.face
	var description: Array = VoxelMesher.FACES[face]
	var stretch_u: Vector3 = Vector3(description[1]) * (record.size.x - 1)
	var stretch_v: Vector3 = Vector3(description[2]) * (record.size.y - 1)
	var stretches := [Vector3.ZERO, stretch_u, stretch_u + stretch_v, stretch_v]
	var result := PackedVector3Array()
	for index in VoxelMesher.CORNER_SIGNS.size():
		var offset := _unit_corner(description, VoxelMesher.CORNER_SIGNS[index])
		result.append(Vector3(record.cell) + offset + stretches[index])
	return result


static func _unit_corner(description: Array, signs: Vector2i) -> Vector3:
	var normal := Vector3(description[0])
	var center := Vector3(0.5, 0.5, 0.5) + normal * 0.5
	var step: Vector3 = Vector3(description[1]) * signs.x + Vector3(description[2]) * signs.y
	return center + step * 0.5
