@tool
class_name DioramaBlueprint
extends WorldBlueprint
## The ref1 island: WorldLayout's forest and meadow, AssetPlacer's trees, TerrainBuilder's
## ground, and the footpath from the cabin door to the front edge.

const PATH_WIDTH := 12

var params: DioramaParams
var layout: WorldLayout
var path_rect: Rect2i


func _init(diorama: DioramaParams) -> void:
	params = diorama
	layout = WorldLayout.new(diorama)
	var door := layout.cabin_position() + DioramaGenerator.CABIN_DOOR_OFFSET
	var length := diorama.island_size - door.z
	path_rect = Rect2i(door.x - PATH_WIDTH / 2, door.z, PATH_WIDTH, length)


func place_assets(
	footprints: Dictionary[StringName, int], _bounds: Dictionary[StringName, Rect2i] = {}
) -> Array[AssetPlacement]:
	return AssetPlacer.place(params, layout, footprints)


func build_terrain(
	grid: VoxelGrid, palette: VoxelPalette, placements: Array[AssetPlacement]
) -> void:
	TerrainBuilder.build(grid, palette, params, layout, placements, path_rect)
