@tool
class_name DefaultPalette
## The diorama's colours, picked from the factory hall sprite and the style references.

# [name, sRGB hex, variation, emission energy (0 = not emissive), optional: hidden]
const ENTRIES: Array = [
	[&"brick", "a04a35", 0.10, 0.0],
	[&"brick_dark", "7c3527", 0.10, 0.0],
	[&"mortar", "9a8f80", 0.05, 0.0],
	[&"slate", "6c7078", 0.08, 0.0],
	[&"slate_dark", "4f535c", 0.08, 0.0],
	[&"moss", "6f7d2c", 0.14, 0.0],
	[&"moss_light", "b8c23a", 0.14, 0.0],
	[&"plaster", "d8cdb2", 0.05, 0.0],
	[&"timber", "4a3020", 0.08, 0.0],
	[&"wood_door", "6e4529", 0.10, 0.0],
	[&"window_frame", "3b2a1e", 0.05, 0.0],
	[&"window_glow", "ffc46b", 0.06, 2.5],
	[&"lantern_glow", "ffb35c", 0.04, 4.0],
	[&"ivy", "3f6b2a", 0.15, 0.0],
	[&"ivy_dark", "2b4d20", 0.15, 0.0],
	[&"grass_light", "a3b545", 0.06, 0.0],
	[&"grass_mid", "86a03a", 0.06, 0.0],
	[&"grass_dark", "647f2f", 0.06, 0.0],
	[&"grass_tuft", "4a7a26", 0.12, 0.0],
	[&"dirt", "5b3f2b", 0.10, 0.0],
	[&"dirt_dark", "3f2b1f", 0.10, 0.0],
	[&"path", "a89070", 0.10, 0.0],
	[&"path_stone", "8a857a", 0.10, 0.0],
	[&"bark", "4d3526", 0.10, 0.0],
	[&"bark_birch", "d9d6cc", 0.08, 0.0],
	[&"leaves", "3f7a2e", 0.12, 0.0],
	[&"leaves_dark", "2c5a24", 0.12, 0.0],
	[&"leaves_light", "6a9a36", 0.12, 0.0],
	[&"pine", "2f5a3c", 0.10, 0.0],
	[&"pine_dark", "21432d", 0.10, 0.0],
	[&"firewood", "8a5a34", 0.14, 0.0],
	[&"flower_white", "eeeadf", 0.04, 0.0],
	[&"flower_yellow", "e8c23a", 0.06, 0.0],
	[&"flower_red", "c23a2e", 0.06, 0.0],
	[&"flower_purple", "8a5ab0", 0.06, 0.0],
	[&"stone_step", "7a766d", 0.08, 0.0],
	# ref1_insel.png: blue-grey pines, yellow-green meadow, dark forest floor, log cabin.
	[&"pine_blue", "5f7a68", 0.10, 0.0],
	[&"pine_blue_dark", "425a4c", 0.10, 0.0],
	[&"pine_blue_light", "86a08c", 0.10, 0.0],
	[&"birch_orange", "e0902c", 0.08, 0.0],
	[&"birch_yellow", "e8b83a", 0.08, 0.0],
	[&"meadow_light", "86a83c", 0.06, 0.0],
	[&"meadow_mid", "6f9434", 0.06, 0.0],
	[&"meadow_dark", "5a7f2c", 0.06, 0.0],
	[&"forest_floor", "4a3424", 0.10, 0.0],
	[&"forest_floor_dark", "33231a", 0.10, 0.0],
	[&"undergrowth", "557a35", 0.12, 0.0],
	[&"undergrowth_light", "6c8f40", 0.12, 0.0],
	[&"log", "5a3a24", 0.10, 0.0],
	[&"log_dark", "3f2818", 0.10, 0.0],
	[&"log_end", "d89a62", 0.08, 0.0],
	[&"roof_shingle", "8b8890", 0.08, 0.0],
	[&"roof_shingle_dark", "6a676e", 0.08, 0.0],
	# ref4–ref8: summer
	[&"pine_green", "4f7f5a", 0.10, 0.0],
	[&"pine_green_dark", "3a6145", 0.10, 0.0],
	[&"pine_green_light", "6d9a6f", 0.10, 0.0],
	[&"birch_leaves", "5f9a36", 0.12, 0.0],
	[&"birch_leaves_light", "86b843", 0.12, 0.0],
	[&"birch_leaves_dark", "3f7326", 0.12, 0.0],
	[&"birch_mark", "2a2a28", 0.06, 0.0],
	[&"oak_leaves", "3f7a2a", 0.12, 0.0],
	[&"oak_leaves_light", "5f9a36", 0.12, 0.0],
	[&"oak_leaves_dark", "2a5220", 0.12, 0.0],
	[&"foundation_stone", "8a8986", 0.08, 0.0],
	[&"foundation_stone_dark", "5f5e5b", 0.08, 0.0],
	[&"slate_light", "a9a6ab", 0.08, 0.0],
	[&"door_dark", "1c1410", 0.05, 0.0],
	[&"hidden", "000000", 0.0, 0.0, true],
]


static func build() -> VoxelPalette:
	var palette := VoxelPalette.new()
	for entry: Array in ENTRIES:
		palette.add(_make_definition(entry))
	return palette


static func _make_definition(entry: Array) -> VoxelMaterialDef:
	var definition := VoxelMaterialDef.new()
	definition.name = entry[0]
	definition.color = Color(entry[1])
	definition.variation = entry[2]
	definition.emission_energy = entry[3]
	definition.emissive = entry[3] > 0.0
	definition.hidden = entry.size() > 4 and entry[4]
	return definition
