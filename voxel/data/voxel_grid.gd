@tool
class_name VoxelGrid
extends RefCounted
## Sparse voxel storage: only chunks that ever received a solid voxel exist.

const CHUNK_SIZE := 32
const CHUNK_SHIFT := 5
const CHUNK_MASK := 31
const CHUNK_VOLUME := CHUNK_SIZE * CHUNK_SIZE * CHUNK_SIZE

var _chunks: Dictionary[Vector3i, PackedByteArray] = {}


static func chunk_key_of(position: Vector3i) -> Vector3i:
	# Arithmetic shift floors negative values, unlike integer division.
	return Vector3i(position.x >> CHUNK_SHIFT, position.y >> CHUNK_SHIFT, position.z >> CHUNK_SHIFT)


static func local_index_of(position: Vector3i) -> int:
	return (
		(position.x & CHUNK_MASK)
		+ ((position.y & CHUNK_MASK) << CHUNK_SHIFT)
		+ ((position.z & CHUNK_MASK) << (CHUNK_SHIFT * 2))
	)


func set_voxel(position: Vector3i, id: int) -> void:
	var key := chunk_key_of(position)
	if not _chunks.has(key):
		if id == 0:
			return
		var fresh := PackedByteArray()
		fresh.resize(CHUNK_VOLUME)
		_chunks[key] = fresh
	_chunks[key][local_index_of(position)] = id


func get_voxel(position: Vector3i) -> int:
	var key := chunk_key_of(position)
	if not _chunks.has(key):
		return 0
	return _chunks[key][local_index_of(position)]


func fill_box(corner_a: Vector3i, corner_b: Vector3i, id: int) -> void:
	var low := corner_a.min(corner_b)
	var high := corner_a.max(corner_b)
	for z in range(low.z, high.z + 1):
		for y in range(low.y, high.y + 1):
			for x in range(low.x, high.x + 1):
				set_voxel(Vector3i(x, y, z), id)


func fill_ellipsoid(center: Vector3, radii: Vector3, id: int, only_empty: bool = false) -> void:
	var low := Vector3i((center - radii).floor())
	var high := Vector3i((center + radii).ceil())
	for z in range(low.z, high.z + 1):
		for y in range(low.y, high.y + 1):
			for x in range(low.x, high.x + 1):
				var offset := (Vector3(x, y, z) - center) / radii
				if offset.length_squared() > 1.0:
					continue
				var position := Vector3i(x, y, z)
				if only_empty and get_voxel(position) != 0:
					continue
				set_voxel(position, id)


func chunk_keys() -> Array[Vector3i]:
	return _chunks.keys()


func get_chunk(key: Vector3i) -> PackedByteArray:
	return _chunks.get(key, PackedByteArray())


## Integer box around every solid voxel; size zero when the grid is empty.
func bounds() -> AABB:
	var low := Vector3i(1 << 30, 1 << 30, 1 << 30)
	var high := -low
	for key: Vector3i in _chunks:
		var data := _chunks[key]
		var origin := key * CHUNK_SIZE
		for index in data.size():
			if data[index] != 0:
				var position := origin + position_of_index(index)
				low = low.min(position)
				high = high.max(position)
	if high.x < low.x:
		return AABB()
	return AABB(Vector3(low), Vector3(high - low + Vector3i.ONE))


static func position_of_index(index: int) -> Vector3i:
	return Vector3i(
		index & CHUNK_MASK, (index >> CHUNK_SHIFT) & CHUNK_MASK, index >> (CHUNK_SHIFT * 2)
	)


func set_chunk(key: Vector3i, data: PackedByteArray) -> void:
	_chunks[key] = data


func erase_chunk(key: Vector3i) -> void:
	_chunks.erase(key)


func voxel_count() -> int:
	var total := 0
	for key in _chunks:
		total += chunk_voxel_count(key)
	return total


func chunk_voxel_count(key: Vector3i) -> int:
	return CHUNK_VOLUME - get_chunk(key).count(0)


## Solid voxels without the hidden filler, i.e. the cubes that can ever be drawn.
func drawn_voxel_count(palette: VoxelPalette) -> int:
	var total := voxel_count()
	for index in palette.materials.size():
		if palette.materials[index].hidden:
			for key in _chunks:
				total -= _chunks[key].count(index + 1)
	return total
