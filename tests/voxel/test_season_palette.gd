extends GutTest
## The shaders read every material colour from this texture; a wrong row or a missing linear
## conversion shifts the whole world's colours.

var palette: VoxelPalette
var image: Image


func before_all() -> void:
	palette = DefaultPalette.build()
	image = SeasonPalette.build_image(palette)


func test_image_is_256_by_4_float() -> void:
	assert_eq(image.get_size(), Vector2i(256, 4))
	assert_eq(image.get_format(), Image.FORMAT_RGBAF)
	assert_eq(image.get_pixel(0, SeasonPalette.SUMMER), Color.BLACK)


func test_summer_row_is_linear_material_colour() -> void:
	var id := palette.id_of(&"bark")
	var expected := palette.get_def(id).color.srgb_to_linear()
	assert_true(image.get_pixel(id, SeasonPalette.SUMMER).is_equal_approx(expected))


func test_material_without_seasons_repeats_summer() -> void:
	var id := palette.id_of(&"brick")
	var summer := image.get_pixel(id, SeasonPalette.SUMMER)
	for row in 4:
		assert_true(image.get_pixel(id, row).is_equal_approx(summer), "row %d" % row)


func test_autumn_row_uses_override() -> void:
	var id := palette.id_of(&"oak_leaves")
	var autumn := Color(DefaultPalette.SEASONS[&"oak_leaves"][1]).srgb_to_linear()
	assert_true(image.get_pixel(id, SeasonPalette.AUTUMN).is_equal_approx(autumn))
	assert_false(autumn.is_equal_approx(image.get_pixel(id, SeasonPalette.SUMMER)))


func test_palette_fills_four_season_colours() -> void:
	var definition := palette.get_def(palette.id_of(&"oak_leaves"))
	assert_eq(definition.season_colors.size(), 4)
	assert_true(definition.season_colors[1].is_equal_approx(definition.color))
	assert_eq(palette.get_def(palette.id_of(&"brick")).season_colors.size(), 0)
