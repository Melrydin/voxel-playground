@tool
class_name SeasonPalette
## Bakes every material's colour per season into the texture the voxel shaders read:
## column = material id, row = season, linear colour so the shader needs no conversion.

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
			image.set_pixel(index + 1, row, color_in_season(definition, row).srgb_to_linear())
	return image


static func color_in_season(definition: VoxelMaterialDef, row: int) -> Color:
	if definition.season_colors.size() == ROWS:
		return definition.season_colors[row]
	return definition.color
