@tool
class_name AssetCatalog
## Every voxel asset the build tool writes, by name. Each variant has a fixed seed, so the
## committed .vxa files can be rebuilt bit for bit.

const WORKSHOP_RECIPE := preload("res://assets/recipes/workshop_recipe.gd")
const PINE_HEIGHTS: Array[int] = [160, 190, 215, 245, 270, 300]
const BIRCH_HEIGHTS: Array[int] = [150, 180]
const OAK_HEIGHTS: Array[int] = [70, 85, 100]
const BUSH_SIZES: Array[float] = [9.0, 12.0, 15.0]


static func names() -> Array[StringName]:
	var result: Array[StringName] = []
	for index in PINE_HEIGHTS.size():
		result.append(StringName("pine_%d" % (index + 1)))
	for index in BIRCH_HEIGHTS.size():
		result.append(StringName("birch_%d" % (index + 1)))
	for index in OAK_HEIGHTS.size():
		result.append(StringName("oak_%d" % (index + 1)))
	for index in BUSH_SIZES.size():
		result.append(StringName("bush_%d" % (index + 1)))
	result.append(&"cabin")
	result.append(&"factory_hall")
	result.append(&"workshop")
	return result


static func build(asset_name: StringName, palette: VoxelPalette) -> VoxelAsset:
	if asset_name == &"cabin":
		return _asset(asset_name, palette, CabinRecipe.new(palette, hash("cabin")).build())
	if asset_name == &"factory_hall":
		return _asset(asset_name, palette, HallRecipe.build_asset(palette))
	if asset_name == &"workshop":
		return _asset(asset_name, palette, WORKSHOP_RECIPE.new(palette, hash("workshop")).build())
	var family := String(asset_name).rsplit("_", true, 1)
	var index := int(family[1]) - 1
	var trees := TreeRecipes.new(palette, hash(String(asset_name)))
	match family[0]:
		"pine":
			trees.build_pine(PINE_HEIGHTS[index])
		"birch":
			trees.build_birch(BIRCH_HEIGHTS[index])
		"oak":
			trees.build_oak(OAK_HEIGHTS[index])
		"bush":
			trees.build_bush(BUSH_SIZES[index])
		_:
			Log.error("unknown asset: %s" % asset_name, "Assets")
			return null
	return _asset(asset_name, palette, trees.grid)


static func _asset(asset_name: StringName, palette: VoxelPalette, grid: VoxelGrid) -> VoxelAsset:
	var asset := VoxelAsset.new()
	asset.name = asset_name
	asset.palette = palette
	asset.grid = grid
	return asset
