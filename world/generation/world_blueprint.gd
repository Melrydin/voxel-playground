@tool
class_name WorldBlueprint
extends RefCounted
## How one world type is laid out: where the assets stand and what the terrain looks like.


## The assets place_assets can use; a streaming world meshes only these. Empty means every asset.
func placeable_assets() -> Array[StringName]:
	return []


func place_assets(
	_footprints: Dictionary[StringName, int], _bounds: Dictionary[StringName, Rect2i] = {}
) -> Array[AssetPlacement]:
	return []


## The placements whose pivot lies in area. Worlds that cannot place a part alone filter the
## full placement.
func place_assets_in(
	footprints: Dictionary[StringName, int], bounds: Dictionary[StringName, Rect2i], area: Rect2i
) -> Array[AssetPlacement]:
	return place_assets(footprints, bounds).filter(
		func(placement: AssetPlacement) -> bool:
			return area.has_point(Vector2i(placement.position.x, placement.position.z))
	)


func build_terrain(
	_grid: VoxelGrid, _palette: VoxelPalette, _placements: Array[AssetPlacement]
) -> void:
	pass


## Only the columns inside area, for worlds that can build a part alone; the others build
## everything.
func build_terrain_region(grid: VoxelGrid, palette: VoxelPalette, _area: Rect2i) -> void:
	var no_placements: Array[AssetPlacement] = []
	build_terrain(grid, palette, no_placements)


## The voxel layer agents stand on at (x, z): the first empty one above the ground. Worlds
## that do not know their ground say 0.
func ground_height(_x: int, _z: int) -> int:
	return 0


## Whether agents may stand on the ground column at (x, z) in voxels; water is not ground.
func is_walkable_ground(_x: int, _z: int) -> bool:
	return true


## Flow of the world's water for the water shader; null when the world has none.
func flow_map() -> Image:
	return null
