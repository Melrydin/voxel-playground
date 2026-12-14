@tool
class_name CoarseTerrain
## A region's grid at half resolution for the far mesh. Majority downsampling alone would lose
## the meadow patches: the ground is a surface voxel over a uniform dark layer, so the dark
## layer wins every coarse cell. The topmost coarse voxel of each column takes the surface's
## colour instead.

## The ground is only two voxels thick, and the trail and river bed one: a coarse cell holding
## half its fine cells is already surface, where the assets' threshold of five would cut holes.
const SOLID_THRESHOLD := 4
const COLUMN_OFFSETS: Array[Vector2i] = [
	Vector2i(0, 0), Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1)
]


## The fine grid's coarse copy, cell c covering fine cells pivot + 2c + {0,1}³, kept to the
## region_cells coarse columns of the region itself.
static func downsample(
	grid: VoxelGrid, palette: VoxelPalette, pivot: Vector3i, region_cells: int
) -> VoxelAsset:
	var asset := VoxelAsset.new()
	asset.grid = grid
	asset.palette = palette
	asset.pivot = pivot
	var coarse := VoxelDownsampler.downsample(asset, SOLID_THRESHOLD)
	_clip(coarse.grid, region_cells)
	_recolour_surface(coarse.grid, grid, pivot)
	return coarse


## Columns are found per full-height stack of chunks, so terrain may cross a chunk boundary.
static func _recolour_surface(coarse: VoxelGrid, fine: VoxelGrid, pivot: Vector3i) -> void:
	var stacks: Dictionary[Vector2i, Array] = {}
	for key in coarse.chunk_keys():
		var stack: Array = stacks.get(Vector2i(key.x, key.z), [])
		stack.append(key)
		stacks[Vector2i(key.x, key.z)] = stack
	for stack: Array in stacks.values():
		stack.sort_custom(func(a: Vector3i, b: Vector3i) -> bool: return a.y > b.y)
		_recolour_stack(coarse, fine, pivot, stack)


static func _recolour_stack(
	coarse: VoxelGrid, fine: VoxelGrid, pivot: Vector3i, stack: Array
) -> void:
	for column in VoxelGrid.CHUNK_SIZE * VoxelGrid.CHUNK_SIZE:
		for key: Vector3i in stack:
			var top := _top_index(coarse.get_chunk(key), column)
			if top < 0:
				continue
			var cell := (
				key * VoxelGrid.CHUNK_SIZE
				+ Vector3i(column & VoxelGrid.CHUNK_MASK, top, column >> VoxelGrid.CHUNK_SHIFT)
			)
			var id := _surface_id(fine, pivot + cell * 2)
			if id != 0 and coarse.get_voxel(cell) != id:
				coarse.set_voxel(cell, id)
			break


## The index of the highest solid voxel in a chunk's column (x | z << 5), or -1.
static func _top_index(data: PackedByteArray, column: int) -> int:
	var base := (column & VoxelGrid.CHUNK_MASK) | ((column >> VoxelGrid.CHUNK_SHIFT) << 10)
	for local_y in range(VoxelGrid.CHUNK_SIZE - 1, -1, -1):
		if data[base | (local_y << VoxelGrid.CHUNK_SHIFT)] != 0:
			return local_y
	return -1


## The most frequent topmost fine voxel of a coarse top cell's four columns; ties go to the first
## met, as in the downsampler.
static func _surface_id(fine: VoxelGrid, corner: Vector3i) -> int:
	return _most_frequent(_column_tops(fine, corner))


## The topmost fine voxel of each of the four columns of a coarse cell, empty columns left out.
static func _column_tops(fine: VoxelGrid, corner: Vector3i) -> Array[int]:
	var tops: Array[int] = []
	for offset in COLUMN_OFFSETS:
		var id := fine.get_voxel(corner + Vector3i(offset.x, 1, offset.y))
		if id == 0:
			id = fine.get_voxel(corner + Vector3i(offset.x, 0, offset.y))
		if id != 0:
			tops.append(id)
	return tops


## Ties go to the first met, as in the downsampler.
static func _most_frequent(ids: Array[int]) -> int:
	if ids.is_empty():
		return 0
	var best := ids[0]
	for id in ids:
		if ids.count(id) > ids.count(best):
			best = id
	return best


## The fine border column, half a coarse cell wide, would otherwise survive the lower threshold
## and overlap the neighbouring region's mesh.
static func _clip(grid: VoxelGrid, region_cells: int) -> void:
	for key in grid.chunk_keys():
		var origin := key * VoxelGrid.CHUNK_SIZE
		if origin.x < 0 or origin.z < 0 or origin.x >= region_cells or origin.z >= region_cells:
			grid.erase_chunk(key)
		elif (
			origin.x + VoxelGrid.CHUNK_SIZE > region_cells
			or origin.z + VoxelGrid.CHUNK_SIZE > region_cells
		):
			_clip_chunk(grid, key, region_cells)


static func _clip_chunk(grid: VoxelGrid, key: Vector3i, region_cells: int) -> void:
	var data := grid.get_chunk(key)
	var origin := key * VoxelGrid.CHUNK_SIZE
	for index in data.size():
		var position := origin + VoxelGrid.position_of_index(index)
		if position.x >= region_cells or position.z >= region_cells:
			data[index] = 0
	grid.set_chunk(key, data)
