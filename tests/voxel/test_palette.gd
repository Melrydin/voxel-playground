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
		&"brick", &"slate", &"moss", &"window_glow", &"grass_light", &"leaves", &"pine", &"dirt"
	]:
		assert_gt(palette.id_of(material_name), 0, str(material_name))
	assert_true(palette.get_def(palette.id_of(&"window_glow")).emissive)
	assert_false(palette.get_def(palette.id_of(&"brick")).emissive)


func test_default_palette_has_ref1_colours() -> void:
	var palette := DefaultPalette.build()
	for material_name: StringName in [
		&"pine_blue",
		&"pine_blue_dark",
		&"pine_blue_light",
		&"birch_orange",
		&"birch_yellow",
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
