extends GutTest


func test_ids_start_at_one() -> void:
	var palette := VoxelPalette.new()
	var definition := VoxelMaterialDef.new()
	definition.name = &"a"
	assert_eq(palette.add(definition), 1)
	assert_eq(palette.id_of(&"a"), 1)
	assert_eq(palette.get_def(1).name, &"a")


func test_default_palette_has_required_names() -> void:
	var palette := DefaultPalette.build()
	for material_name: StringName in [
		&"brick", &"slate", &"moss", &"window_glow", &"grass_tuft", &"leaves", &"pine", &"dirt"
	]:
		assert_gt(palette.id_of(material_name), 0, str(material_name))
	assert_true(palette.get_def(palette.id_of(&"window_glow")).emissive)
	assert_false(palette.get_def(palette.id_of(&"brick")).emissive)


func test_default_palette_has_ref1_colours() -> void:
	var palette := DefaultPalette.build()
	for material_name: StringName in [
		&"meadow_light",
		&"meadow_mid",
		&"meadow_dark",
		&"forest_floor",
		&"forest_floor_dark",
		&"undergrowth",
		&"undergrowth_light",
		&"log",
		&"log_dark",
		&"log_end",
		&"roof_shingle",
		&"roof_shingle_dark"
	]:
		assert_true(palette.has(material_name), str(material_name))


## ref4–ref8 bring a summer look; the recipes rely on these names.
func test_default_palette_has_summer_colours() -> void:
	var palette := DefaultPalette.build()
	for material_name: StringName in [
		&"pine_green",
		&"pine_green_dark",
		&"pine_green_light",
		&"birch_leaves",
		&"birch_leaves_light",
		&"birch_leaves_dark",
		&"birch_mark",
		&"oak_leaves",
		&"oak_leaves_light",
		&"oak_leaves_dark",
		&"foundation_stone",
		&"foundation_stone_dark",
		&"slate_light",
		&"door_dark"
	]:
		assert_true(palette.has(material_name), str(material_name))
	var meadow := palette.get_def(palette.id_of(&"meadow_mid")).color
	assert_gt(meadow.g - meadow.r, 0.12, "the meadow reads green, not yellow")


func test_water_is_liquid() -> void:
	var palette := DefaultPalette.build()
	for material_name: StringName in [&"water", &"water_deep"]:
		assert_true(palette.get_def(palette.id_of(material_name)).liquid, str(material_name))
	assert_false(palette.get_def(palette.id_of(&"river_stone")).liquid)
	assert_false(palette.get_def(palette.id_of(&"brick")).liquid)
