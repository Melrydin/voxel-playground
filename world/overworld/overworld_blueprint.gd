@tool
class_name OverworldBlueprint
extends WorldBlueprint
## The ref3 overworld: OverworldLayout's river, path and forest edge, OverworldPlacer's oaks and
## bushes, OverworldTerrain's ground, and the river's current for the water shader.

var params: OverworldParams
var layout: OverworldLayout


func _init(overworld: OverworldParams) -> void:
	params = overworld
	layout = OverworldLayout.new(overworld)


func placeable_assets() -> Array[StringName]:
	var names: Array[StringName] = []
	names.append_array(AssetPlacer.OAKS)
	names.append_array(AssetPlacer.BUSHES)
	names.append_array(
		[OverworldPlacer.CABIN_ASSET, OverworldPlacer.HALL_ASSET, OverworldPlacer.PEN_ASSET]
	)
	return names


func place_assets(
	footprints: Dictionary[StringName, int], bounds: Dictionary[StringName, Rect2i] = {}
) -> Array[AssetPlacement]:
	var hall: Rect2i = bounds.get(OverworldPlacer.HALL_ASSET, Rect2i())
	var pen: Rect2i = bounds.get(OverworldPlacer.PEN_ASSET, Rect2i())
	return OverworldPlacer.place(params, layout, footprints, hall, pen)


func place_assets_in(
	footprints: Dictionary[StringName, int], bounds: Dictionary[StringName, Rect2i], area: Rect2i
) -> Array[AssetPlacement]:
	var hall: Rect2i = bounds.get(OverworldPlacer.HALL_ASSET, Rect2i())
	var pen: Rect2i = bounds.get(OverworldPlacer.PEN_ASSET, Rect2i())
	return OverworldPlacer.place_in(params, layout, footprints, area, hall, pen)


func build_terrain(
	grid: VoxelGrid, palette: VoxelPalette, _placements: Array[AssetPlacement]
) -> void:
	OverworldTerrain.build(grid, palette, params, layout)


func build_terrain_region(grid: VoxelGrid, palette: VoxelPalette, area: Rect2i) -> void:
	OverworldTerrain.build_region(grid, palette, params, layout, area)


func ground_height(x: int, z: int) -> int:
	if layout.is_on_path(x, z):
		return params.ground_y - OverworldTerrain.TRAIL_DEPTH
	return params.ground_y


func is_walkable_ground(x: int, z: int) -> bool:
	return not layout.is_river(x, z)


func flow_map() -> Image:
	return FlowMap.build(layout, params)
