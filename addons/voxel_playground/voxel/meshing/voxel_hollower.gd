@tool
class_name VoxelHollower
## Drops the cubes of an asset that nobody can see. Buried visible cubes first turn into
## hidden filler; then filler that touches neither air nor a visible cube goes. What stays is
## the visible skin with one sealing layer of filler behind it, so every face and its baked
## AO stay exactly as they were. Both steps read the grid as it was before the step.

const SIZE := VoxelGrid.CHUNK_SIZE
const SIDES := [
	1, -1, VoxelMesher.STRIDE_Y, -VoxelMesher.STRIDE_Y, VoxelMesher.STRIDE_Z, -VoxelMesher.STRIDE_Z
]


static func hollow(grid: VoxelGrid, palette: VoxelPalette) -> void:
	if not palette.has(&"hidden"):
		return
	var hidden := palette.id_of(&"hidden")
	var drawn := _drawn_ids(palette)
	var air := PackedByteArray()
	air.resize(VoxelPalette.MAX_MATERIALS + 1)
	air[0] = 1
	var only_hidden := PackedByteArray()
	only_hidden.resize(VoxelPalette.MAX_MATERIALS + 1)
	only_hidden[hidden] = 1
	var open := drawn.duplicate()
	open[0] = 1
	_rewrite_grid(grid, drawn, air, hidden)
	_rewrite_grid(grid, only_hidden, open, 0)


## One flag per id: 1 for every material that is drawn (not air, not hidden).
static func _drawn_ids(palette: VoxelPalette) -> PackedByteArray:
	var flags := PackedByteArray()
	flags.resize(VoxelPalette.MAX_MATERIALS + 1)
	for index in palette.materials.size():
		flags[index + 1] = 0 if palette.materials[index].hidden else 1
	return flags


## Every voxel whose id is flagged in `sources` and that touches no id flagged in `exposing`
## becomes `target`. All chunks are computed from the old grid before any is written back.
static func _rewrite_grid(
	grid: VoxelGrid, sources: PackedByteArray, exposing: PackedByteArray, target: int
) -> void:
	var updated: Dictionary[Vector3i, PackedByteArray] = {}
	for key in grid.chunk_keys():
		var padded := VoxelMesher.build_padded(grid, key)
		updated[key] = _rewrite_chunk(padded, grid.get_chunk(key), sources, exposing, target)
	for key in updated:
		if updated[key].count(0) == VoxelGrid.CHUNK_VOLUME:
			grid.erase_chunk(key)
		else:
			grid.set_chunk(key, updated[key])


static func _rewrite_chunk(
	padded: PackedByteArray,
	chunk: PackedByteArray,
	sources: PackedByteArray,
	exposing: PackedByteArray,
	target: int
) -> PackedByteArray:
	var result := chunk.duplicate()
	var index := 0
	for z in SIZE:
		for y in SIZE:
			var row := 1 + (y + 1) * VoxelMesher.STRIDE_Y + (z + 1) * VoxelMesher.STRIDE_Z
			for x in SIZE:
				if sources[chunk[index]] == 1 and not _touches(padded, row + x, exposing):
					result[index] = target
				index += 1
	return result


static func _touches(padded: PackedByteArray, center: int, flags: PackedByteArray) -> bool:
	for side: int in SIDES:
		if flags[padded[center + side]] == 1:
			return true
	return false
