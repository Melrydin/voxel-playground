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


func place_assets(footprints: Dictionary[StringName, int]) -> Array[AssetPlacement]:
	return OverworldPlacer.place(params, layout, footprints)


func build_terrain(
	grid: VoxelGrid, palette: VoxelPalette, _placements: Array[AssetPlacement]
) -> void:
	OverworldTerrain.build(grid, palette, params, layout)


func flow_map() -> Image:
	return FlowMap.build(layout, params)
