@tool
class_name SeasonPalette
## Bakes every material's colour per season into the texture the voxel shaders read:
## column = material id, row = season, linear colour so the shader needs no conversion.
## Alpha holds the material's brightness variation, the same in every season.

const SPRING := 0
const SUMMER := 1
const AUTUMN := 2
const WINTER := 3
const WIDTH := 256
const ROWS := 4


static func build_image(palette: VoxelPalette) -> Image:
	var image := Image.create_empty(WIDTH, ROWS, false, Image.FORMAT_RGBAF)
	image.fill(Color.BLACK)
	for index in palette.materials.size():
		var definition := palette.materials[index]
		for row in ROWS:
			var linear := color_in_season(definition, row).srgb_to_linear()
			image.set_pixel(index + 1, row, Color(linear, definition.variation))
	return image


## True when every local id reads a world column that has the same variation, so a shader can take
## the variation from the palette instead of a vertex attribute.
static func can_share_variation(local: VoxelPalette, world: VoxelPalette) -> bool:
	for index in local.materials.size():
		var column := local.color_id_of(index + 1)
		if column <= 0 or column > world.materials.size():
			return false
		if not is_equal_approx(local.materials[index].variation, world.get_def(column).variation):
			return false
	return true


static func color_in_season(definition: VoxelMaterialDef, row: int) -> Color:
	if definition.season_colors.size() == ROWS:
		return definition.season_colors[row]
	return definition.color
