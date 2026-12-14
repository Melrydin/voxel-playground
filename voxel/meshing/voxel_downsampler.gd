@tool
class_name VoxelDownsampler
## Halves an asset's resolution for its shadow copy. Coarse cell c covers the fine cells
## pivot + 2c + {0,1}³, so the copy lands on the full asset at any pivot. The copy's pivot
## is zero and it is drawn at twice the voxel size.

## A coarse cell is solid from this many of its 8 fine cells on: a copy that pokes out of the
## full surface would shade that surface itself.
const SOLID_THRESHOLD := 5

const NATIVE_CLASS := &"VoxelDownsamplerNative"


## solid_threshold lowers the bar for thin shells such as the terrain's two-voxel ground.
static func downsample(asset: VoxelAsset, solid_threshold: int = SOLID_THRESHOLD) -> VoxelAsset:
	if (
		VoxelMesher.is_native_enabled()
		and ClassDB.class_has_method(NATIVE_CLASS, &"downsample_chunks")
	):
		return downsample_native(asset, solid_threshold)
	return downsample_gdscript(asset, solid_threshold)


static func downsample_gdscript(
	asset: VoxelAsset, solid_threshold: int = SOLID_THRESHOLD
) -> VoxelAsset:
	var coarse := _empty_copy(asset)
	var hidden_flags := _hidden_flags(asset.palette)
	for cell in _touched_cells(asset):
		var id := _cell_id(asset, cell, hidden_flags, solid_threshold)
		if id != 0:
			coarse.grid.set_voxel(cell, id)
	return coarse


static func downsample_native(
	asset: VoxelAsset, solid_threshold: int = SOLID_THRESHOLD
) -> VoxelAsset:
	var coarse := _empty_copy(asset)
	var chunks: Dictionary = {}
	for key in asset.grid.chunk_keys():
		chunks[key] = asset.grid.get_chunk(key)
	var result: Dictionary = ClassDB.class_call_static(
		NATIVE_CLASS,
		&"downsample_chunks",
		chunks,
		asset.pivot,
		_hidden_flags(asset.palette),
		solid_threshold
	)
	for key: Vector3i in result:
		coarse.grid.set_chunk(key, result[key])
	return coarse


static func _empty_copy(asset: VoxelAsset) -> VoxelAsset:
	var coarse := VoxelAsset.new()
	coarse.name = asset.name
	coarse.palette = asset.palette
	return coarse


static func _hidden_flags(palette: VoxelPalette) -> PackedByteArray:
	var flags := PackedByteArray()
	flags.resize(VoxelPalette.MAX_MATERIALS + 1)
	for index in palette.materials.size():
		flags[index + 1] = int(palette.materials[index].hidden)
	return flags


## Every coarse cell that holds at least one fine voxel.
static func _touched_cells(asset: VoxelAsset) -> Dictionary[Vector3i, bool]:
	var cells: Dictionary[Vector3i, bool] = {}
	for key in asset.grid.chunk_keys():
		var data := asset.grid.get_chunk(key)
		var origin := key * VoxelGrid.CHUNK_SIZE - asset.pivot
		for index in data.size():
			if data[index] != 0:
				var offset := origin + VoxelGrid.position_of_index(index)
				cells[Vector3i(offset.x >> 1, offset.y >> 1, offset.z >> 1)] = true
	return cells


## The most frequent drawn material of the 8 fine cells, hidden when only filler is there,
## 0 below SOLID_THRESHOLD. Ties go to the material met first.
static func _cell_id(
	asset: VoxelAsset, cell: Vector3i, hidden_flags: PackedByteArray, solid_threshold: int
) -> int:
	var solid := PackedByteArray()
	var base := asset.pivot + cell * 2
	for corner in 8:
		var id := asset.grid.get_voxel(base + Vector3i(corner & 1, (corner >> 1) & 1, corner >> 2))
		if id != 0:
			solid.append(id)
	if solid.size() < solid_threshold:
		return 0
	var drawn := Array(solid).filter(func(id: int) -> bool: return hidden_flags[id] == 0)
	if drawn.is_empty():
		return solid[0]
	return _most_frequent(drawn)


static func _most_frequent(ids: Array) -> int:
	var best: int = ids[0]
	for id: int in ids:
		if ids.count(id) > ids.count(best):
			best = id
	return best
