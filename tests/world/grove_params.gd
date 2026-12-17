extends WorldParams
## A small world that does not stream, for the generator tests: a flat meadow with the cabin in
## the middle and a grid of trees and bushes around it, spread over several asset tiles.

const SPACING := 100
const FAMILIES: Array = [
	[&"pine_1", &"pine_2", &"pine_3"],
	[&"oak_1", &"oak_2", &"oak_3"],
	[&"birch_1", &"birch_2"],
	[&"bush_1", &"bush_2", &"bush_3"],
]

@export var size: int = 700


class GroveBlueprint:
	extends WorldBlueprint

	var params: WorldParams
	var size: int

	func _init(grove: WorldParams, side: int) -> void:
		params = grove
		size = side

	func place_assets(
		footprints: Dictionary[StringName, int], _bounds: Dictionary[StringName, Rect2i] = {}
	) -> Array[AssetPlacement]:
		var placed: Array[AssetPlacement] = []
		var centre := Vector3i(size / 2, params.ground_y, size / 2)
		if footprints.has(&"cabin"):
			placed.append(AssetPlacement.new(&"cabin", centre, 0))
		var index := 0
		for z in range(SPACING / 2, size, SPACING):
			for x in range(SPACING / 2, size, SPACING):
				var spot := Vector3i(x, params.ground_y, z)
				if spot == centre:
					continue
				var family: Array = FAMILIES[index % FAMILIES.size()]
				var asset: StringName = family[(index / FAMILIES.size()) % family.size()]
				if footprints.has(asset):
					placed.append(AssetPlacement.new(asset, spot, index % 4))
				index += 1
		return placed

	func build_terrain(
		grid: VoxelGrid, palette: VoxelPalette, _placements: Array[AssetPlacement]
	) -> void:
		var context := TerrainBuilder.make_context(grid, palette, params)
		for z in size:
			for x in size:
				TerrainBuilder.write_meadow_column(
					context, x, z, TerrainBuilder.meadow_id(context, x, z)
				)


func world_size() -> int:
	return size


func create_blueprint() -> WorldBlueprint:
	return GroveBlueprint.new(self, size)
