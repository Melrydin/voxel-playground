@tool
class_name DefaultPalette
## The world's colours, picked from the factory hall sprite and the style references.

# [name, sRGB hex, variation, emissive, optional: hidden, liquid]
const ENTRIES: Array = [
	[&"brick", "a04a35", 0.10, false],
	[&"brick_dark", "7c3527", 0.10, false],
	[&"mortar", "9a8f80", 0.05, false],
	[&"slate", "6c7078", 0.08, false],
	[&"slate_dark", "4f535c", 0.08, false],
	[&"moss", "6f7d2c", 0.14, false],
	[&"moss_light", "b8c23a", 0.14, false],
	[&"plaster", "d8cdb2", 0.05, false],
	[&"timber", "4a3020", 0.08, false],
	[&"wood_door", "6e4529", 0.10, false],
	[&"window_frame", "3b2a1e", 0.05, false],
	[&"window_glow", "ffc46b", 0.06, true],
	[&"lantern_glow", "ffb35c", 0.04, true],
	[&"ivy", "3f6b2a", 0.15, false],
	[&"ivy_dark", "2b4d20", 0.15, false],
	[&"grass_tuft", "4a7a26", 0.12, false],
	[&"dirt", "5b3f2b", 0.10, false],
	[&"dirt_dark", "3f2b1f", 0.10, false],
	[&"path", "a89070", 0.10, false],
	[&"path_stone", "8a857a", 0.10, false],
	[&"bark", "4d3526", 0.10, false],
	[&"bark_birch", "d9d6cc", 0.08, false],
	[&"leaves", "3f7a2e", 0.12, false],
	[&"leaves_dark", "2c5a24", 0.12, false],
	[&"pine", "2f5a3c", 0.10, false],
	[&"firewood", "8a5a34", 0.14, false],
	[&"flower_white", "eeeadf", 0.04, false],
	[&"flower_yellow", "e8c23a", 0.06, false],
	[&"flower_red", "c23a2e", 0.06, false],
	[&"flower_purple", "8a5ab0", 0.06, false],
	[&"stone_step", "7a766d", 0.08, false],
	# ref1_insel.png: meadow, dark forest floor, log cabin.
	[&"meadow_light", "86a83c", 0.06, false],
	[&"meadow_mid", "6f9434", 0.06, false],
	[&"meadow_dark", "5a7f2c", 0.06, false],
	[&"forest_floor", "4a3424", 0.10, false],
	[&"forest_floor_dark", "33231a", 0.10, false],
	[&"undergrowth", "557a35", 0.12, false],
	[&"undergrowth_light", "6c8f40", 0.12, false],
	[&"log", "64503c", 0.10, false],
	[&"log_dark", "433427", 0.10, false],
	[&"log_end", "e0b088", 0.08, false],
	[&"roof_shingle", "8b8890", 0.08, false],
	[&"roof_shingle_dark", "6a676e", 0.08, false],
	# ref4–ref8: summer
	[&"pine_green", "4f7f5a", 0.10, false],
	[&"pine_green_dark", "3a6145", 0.10, false],
	[&"pine_green_light", "6d9a6f", 0.10, false],
	[&"birch_leaves", "5f9a36", 0.12, false],
	[&"birch_leaves_light", "86b843", 0.12, false],
	[&"birch_leaves_dark", "3f7326", 0.12, false],
	[&"birch_mark", "2a2a28", 0.06, false],
	[&"oak_leaves", "3f7a2a", 0.12, false],
	[&"oak_leaves_light", "5f9a36", 0.12, false],
	[&"oak_leaves_dark", "2a5220", 0.12, false],
	[&"foundation_stone", "8a8986", 0.08, false],
	[&"foundation_stone_dark", "5f5e5b", 0.08, false],
	[&"slate_light", "a9a6ab", 0.08, false],
	[&"door_dark", "1c1410", 0.05, false],
	# ref3: river and puddles
	[&"water", "2d5f8c", 0.05, false, false, true],
	[&"water_deep", "1f4670", 0.05, false, false, true],
	[&"river_stone", "8d8a80", 0.10, false],
	[&"river_stone_dark", "5e5c56", 0.10, false],
	[&"hidden", "000000", 0.0, false, true],
	[&"bark_fissure", "35251d", 0.07, false],
	[&"bark_ridge", "76563b", 0.09, false],
	[&"bark_birch_peel", "afa797", 0.08, false],
	[&"bush_leaves_dark", "203b20", 0.12, false],
	[&"bush_leaves", "345724", 0.12, false],
	[&"bush_leaves_light", "48652c", 0.12, false],
	[&"trail_earth", "b28a5c", 0.045, false],
	[&"trail_earth_light", "c8a373", 0.04, false],
	[&"trail_earth_dark", "947044", 0.055, false],
	[&"trail_mud", "79533a", 0.045, false],
	[&"trail_pebble", "978272", 0.06, false],
	[&"terracotta_tile", "a95439", 0.10, false],
	[&"terracotta_dark", "78372e", 0.09, false],
	[&"terracotta_edge", "bf704a", 0.09, false],
	[&"factory_iron", "554d49", 0.08, false],
	[&"factory_copper", "946242", 0.09, false],
	[&"factory_brass", "c49651", 0.06, false],
	# sheep
	[&"wool", "ece6d6", 0.06, false],
	[&"wool_dark", "3b332d", 0.06, false],
	[&"hoof", "2a2420", 0.05, false],
]

# name -> [spring, autumn, winter] sRGB hex; summer is the entry's own colour.
const SEASONS: Dictionary[StringName, Array] = {
	&"oak_leaves": ["5a9a34", "b5642a", "5d5a3a"],
	&"oak_leaves_light": ["86bf48", "d08a32", "77704a"],
	&"oak_leaves_dark": ["3f7a2a", "8a3e22", "46442e"],
	&"leaves": ["5a9a3c", "b07a2c", "5c5a3c"],
	&"leaves_dark": ["3f7a30", "8a5022", "45452e"],
	&"bush_leaves_dark": ["2c5428", "5a3020", "34342a"],
	&"bush_leaves": ["4a7a30", "8a5a26", "4a4a34"],
	&"bush_leaves_light": ["62903a", "a8782e", "5e5a3e"],
	&"birch_leaves": ["7ec048", "e0b040", "7a7450"],
	&"birch_leaves_light": ["a6d660", "f0cc58", "8e8660"],
	&"birch_leaves_dark": ["5a9a36", "c08a2a", "5e5a3e"],
	&"meadow_light": ["9cc450", "a8a64a", "9a9070"],
	&"meadow_mid": ["84b044", "8c9040", "857c60"],
	&"meadow_dark": ["6c9a38", "737a36", "6c6650"],
	&"grass_tuft": ["5e9a34", "7a7030", "6a6248"],
	&"pine": ["2f5a3c", "2f5a3c", "284e34"],
	&"pine_green": ["4f7f5a", "4f7f5a", "44704e"],
	&"pine_green_dark": ["3a6145", "3a6145", "32553c"],
	&"pine_green_light": ["6d9a6f", "6d9a6f", "5e8862"],
}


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
	definition.emissive = entry[3]
	definition.hidden = entry.size() > 4 and entry[4]
	definition.liquid = entry.size() > 5 and entry[5]
	if SEASONS.has(definition.name):
		var seasons: Array = SEASONS[definition.name]
		definition.season_colors = PackedColorArray(
			[Color(seasons[0]), definition.color, Color(seasons[1]), Color(seasons[2])]
		)
	return definition
