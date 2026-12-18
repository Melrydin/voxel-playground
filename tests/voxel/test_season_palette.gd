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
	var pixel := image.get_pixel(id, SeasonPalette.SUMMER)
	assert_true(Color(pixel, 1.0).is_equal_approx(Color(expected, 1.0)))


func test_material_without_seasons_repeats_summer() -> void:
	var id := palette.id_of(&"brick")
	var summer := image.get_pixel(id, SeasonPalette.SUMMER)
	for row in 4:
		assert_true(image.get_pixel(id, row).is_equal_approx(summer), "row %d" % row)


func test_autumn_row_uses_override() -> void:
	var id := palette.id_of(&"oak_leaves")
	var autumn := Color(DefaultPalette.SEASONS[&"oak_leaves"][1]).srgb_to_linear()
	var pixel := image.get_pixel(id, SeasonPalette.AUTUMN)
	assert_true(Color(pixel, 1.0).is_equal_approx(Color(autumn, 1.0)))
	assert_false(autumn.is_equal_approx(image.get_pixel(id, SeasonPalette.SUMMER)))


func test_palette_fills_four_season_colours() -> void:
	var definition := palette.get_def(palette.id_of(&"oak_leaves"))
	assert_eq(definition.season_colors.size(), 4)
	assert_true(definition.season_colors[1].is_equal_approx(definition.color))
	assert_eq(palette.get_def(palette.id_of(&"brick")).season_colors.size(), 0)


## The terrain variant reads the brightness variation from the palette's alpha instead of a vertex stream.
func test_empty_palette_shares_the_worlds_variation() -> void:
	assert_true(_can_share_variation(VoxelPalette.new(), DefaultPalette.build()))


func test_differing_variation_refuses_sharing() -> void:
	var world := DefaultPalette.build()
	var local := DefaultPalette.build()
	local.materials[0].variation = world.materials[0].variation + 0.1
	assert_false(_can_share_variation(local, world))


func test_season_image_alpha_carries_palette_variation() -> void:
	var world := DefaultPalette.build()
	var season_image := SeasonPalette.build_image(world)
	for row in 4:
		assert_almost_eq(season_image.get_pixel(1, row).a, world.get_def(1).variation, 0.00001)


func test_local_ids_resolve_through_color_ids() -> void:
	var world := DefaultPalette.build()
	var local := VoxelPalette.new()
	local.materials.append(world.get_def(world.id_of(&"bark")))
	local.color_ids = PackedInt32Array([0, world.id_of(&"bark")])
	assert_true(_can_share_variation(local, world))
	local.color_ids = PackedInt32Array([0, 0])
	assert_false(_can_share_variation(local, world))
	local.color_ids = PackedInt32Array([0, 250])
	assert_false(_can_share_variation(local, world))


func _can_share_variation(local: VoxelPalette, world: VoxelPalette) -> bool:
	var image := SeasonPalette.build_image(world)
	for index in local.materials.size():
		var column := local.color_id_of(index + 1)
		if column <= 0 or column > world.materials.size():
			return false
		if not is_equal_approx(
			local.materials[index].variation, image.get_pixel(column, SeasonPalette.SUMMER).a
		):
			return false
	return true
