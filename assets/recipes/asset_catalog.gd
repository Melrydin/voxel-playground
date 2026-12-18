@tool
class_name AssetCatalog
## Every voxel asset the build tool writes, by name. Each variant has a fixed seed, so the
## committed .vxa files can be rebuilt bit for bit.

const WORKSHOP_RECIPE := preload("res://assets/recipes/workshop_recipe.gd")
const PINE_HEIGHTS: Array[int] = [160, 190, 215, 245, 270, 300]
const BIRCH_HEIGHTS: Array[int] = [150, 180]
const OAK_HEIGHTS: Array[int] = [70, 85, 100]
const BUSH_SIZES: Array[float] = [9.0, 12.0, 15.0]
## A leafless twin of a tree, built from the same seed; the generator swaps it in for winter.
const BARE_SUFFIX := "_bare"


static func names() -> Array[StringName]:
	var result: Array[StringName] = []
	for index in PINE_HEIGHTS.size():
		result.append(StringName("pine_%d" % (index + 1)))
	for index in BIRCH_HEIGHTS.size():
		result.append(StringName("birch_%d" % (index + 1)))
	for index in OAK_HEIGHTS.size():
		result.append(StringName("oak_%d" % (index + 1)))
	for index in OAK_HEIGHTS.size():
		result.append(StringName("oak_%d%s" % [index + 1, BARE_SUFFIX]))
	for index in BUSH_SIZES.size():
		result.append(StringName("bush_%d" % (index + 1)))
	result.append(&"cabin")
	result.append(&"factory_hall")
	result.append(&"workshop")
	result.append(&"sheep")
	result.append(&"sheep_pen")
	return result


static func build(asset_name: StringName, palette: VoxelPalette) -> VoxelAsset:
	var single := _build_single(asset_name, palette)
	if single != null:
		return _asset(asset_name, palette, single)
	var base := String(asset_name).trim_suffix(BARE_SUFFIX)
	var bare := base != String(asset_name)
	var family := base.rsplit("_", true, 1)
	var index := int(family[1]) - 1
	var trees := TreeRecipes.new(palette, hash(base))
	match family[0]:
		"pine":
			trees.build_pine(PINE_HEIGHTS[index])
		"birch":
			trees.build_birch(BIRCH_HEIGHTS[index])
		"oak":
			trees.build_oak(OAK_HEIGHTS[index], bare)
		"bush":
			trees.build_bush(BUSH_SIZES[index])
		_:
			VoxelLog.error("unknown asset: %s" % asset_name, "Assets")
			return null
	return _asset(asset_name, palette, trees.grid)


## The assets with one variant only; null for the tree and bush families.
static func _build_single(asset_name: StringName, palette: VoxelPalette) -> VoxelGrid:
	match asset_name:
		&"cabin":
			return CabinRecipe.new(palette, hash("cabin")).build()
		&"factory_hall":
			return HallRecipe.build_asset(palette)
		&"workshop":
			return WORKSHOP_RECIPE.new(palette, hash("workshop")).build()
		&"sheep":
			return SheepRecipe.new(palette, hash("sheep")).build()
		&"sheep_pen":
			return PenRecipe.new(palette).build()
	return null


static func _asset(asset_name: StringName, palette: VoxelPalette, grid: VoxelGrid) -> VoxelAsset:
	var asset := VoxelAsset.new()
	asset.name = asset_name
	asset.palette = palette
	asset.grid = grid
	return asset
