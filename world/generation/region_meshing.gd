@tool
class_name RegionMeshing
extends RefCounted


## The region holding a chunk: a square of region_chunks × region_chunks chunks over the full
## height, so its key has y = 0. Floors negative keys.
static func region_of(chunk_key: Vector3i, region_chunks: int) -> Vector3i:
	return Vector3i(
		floori(float(chunk_key.x) / region_chunks), 0, floori(float(chunk_key.z) / region_chunks)
	)


static func group_by_region(
	chunk_keys: Array[Vector3i], region_chunks: int
) -> Dictionary[Vector3i, Array]:
	var regions: Dictionary[Vector3i, Array] = {}
	for key in chunk_keys:
		var region := region_of(key, region_chunks)
		if not regions.has(region):
			regions[region] = [] as Array[Vector3i]
		regions[region].append(key)
	return regions


## Safe on worker threads: only reads the grid.
static func mesh_region(
	grid: VoxelGrid,
	palette: VoxelPalette,
	region: Vector3i,
	chunk_keys: Array[Vector3i],
	region_chunks: int,
	voxel_size: float,
	native_padding: bool = false
) -> Dictionary:
	var origin := region * region_chunks * VoxelGrid.CHUNK_SIZE
	var parts: Array[Dictionary] = []
	var offsets := PackedVector3Array()
	for key in chunk_keys:
		parts.append(VoxelMesher.build_chunk_arrays(grid, palette, key, voxel_size, native_padding))
		offsets.append(Vector3(key * VoxelGrid.CHUNK_SIZE - origin) * voxel_size)
	return VoxelMeshArrays.merge_arrays(parts, offsets)
