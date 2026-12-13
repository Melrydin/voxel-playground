@tool
class_name WorldBlueprint
extends RefCounted
## How one world type is laid out: where the assets stand and what the terrain looks like.


func place_assets(
	_footprints: Dictionary[StringName, int], _bounds: Dictionary[StringName, Rect2i] = {}
) -> Array[AssetPlacement]:
	return []


func build_terrain(
	_grid: VoxelGrid, _palette: VoxelPalette, _placements: Array[AssetPlacement]
) -> void:
	pass


## Only the columns inside area, for worlds that can build a part alone; the others build
## everything.
func build_terrain_region(grid: VoxelGrid, palette: VoxelPalette, _area: Rect2i) -> void:
	var no_placements: Array[AssetPlacement] = []
	build_terrain(grid, palette, no_placements)


## Flow of the world's water for the water shader; null when the world has none.
func flow_map() -> Image:
	return null
