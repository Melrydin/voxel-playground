extends PlaygroundParams
## A small world that does not stream, for the generator tests: a flat meadow with the cabin in
## the middle and a grid of trees and bushes around it, spread over several asset tiles.

const TUFT_MAX_HEIGHT := 4
const SALT_PLANT := 5
const SALT_FLOWER := 6
const SALT_TUFT := 7
const FLOWERS: Array[StringName] = [
	&"flower_white", &"flower_yellow", &"flower_red", &"flower_purple"
]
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

	var params: PlaygroundParams
	var size: int

	func _init(grove: PlaygroundParams, side: int) -> void:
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

	func build_terrain(grid: VoxelGrid, palette: VoxelPalette) -> void:
		var context := TerrainBuilder.make_context(grid, palette, params)
		for z in size:
			for x in size:
				_write_meadow_column(context, x, z)

	func _write_meadow_column(context: TerrainBuilder.TerrainContext, x: int, z: int) -> void:
		var top := context.params.ground_y - 1
		context.grid.set_voxel(Vector3i(x, top, z), _meadow_id(context, x, z))
		context.grid.set_voxel(Vector3i(x, top - 1, z), context.ids[&"meadow_dark"])
		_maybe_add_plant(context, Vector3i(x, top + 1, z))

	func _meadow_id(context: TerrainBuilder.TerrainContext, x: int, z: int) -> int:
		var value := context.patches.get_noise_2d(x, z) + context.speckle.get_noise_2d(x, z) * 0.15
		if value < -0.15:
			return context.ids[&"meadow_dark"]
		if value > 0.2:
			return context.ids[&"meadow_light"]
		return context.ids[&"meadow_mid"]

	func _maybe_add_plant(context: TerrainBuilder.TerrainContext, base: Vector3i) -> void:
		var chance := WorldHash.unit(context.params.world_seed, base.x, base.z, SALT_PLANT)
		if chance < params.flower_density:
			context.grid.fill_box(base, base + Vector3i(0, 1, 0), context.ids[&"grass_tuft"])
			var pick := WorldHash.range_int(
				params.world_seed, base.x, base.z, SALT_FLOWER, 0, FLOWERS.size() - 1
			)
			var flower: StringName = FLOWERS[pick]
			context.grid.set_voxel(base + Vector3i(0, 2, 0), context.ids[flower])
		elif chance < params.flower_density + params.grass_tuft_density:
			var height := WorldHash.range_int(
				params.world_seed, base.x, base.z, SALT_TUFT, 1, TUFT_MAX_HEIGHT
			)
			context.grid.fill_box(
				base, base + Vector3i(0, height - 1, 0), context.ids[&"grass_tuft"]
			)


func world_size() -> int:
	return size


func create_blueprint() -> WorldBlueprint:
	return GroveBlueprint.new(self, size)
