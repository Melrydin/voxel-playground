extends GutTest
## Placement makes the ref3 look: oaks scattered over the meadow, dense along the edges, bushes
## in between, and nothing standing in the river or on the path.

const FOOTPRINTS: Dictionary[StringName, int] = {
	&"oak_1": 19,
	&"oak_2": 23,
	&"oak_3": 27,
	&"bush_1": 9,
	&"bush_2": 13,
	&"bush_3": 19,
	&"cabin": 40,
}

const OVERWORLD_SCENE := preload("res://demo/scenes/overworld/overworld.tscn")

var params: OverworldParams
var layout: OverworldLayout
var placements: Array[AssetPlacement]


func before_each() -> void:
	params = OverworldParams.new()
	layout = OverworldLayout.new(params)
	placements = OverworldPlacer.place(params, layout, FOOTPRINTS)


func _of_family(prefix: String) -> Array[AssetPlacement]:
	return placements.filter(
		func(placement: AssetPlacement) -> bool: return String(placement.asset).begins_with(prefix)
	)


func test_one_cabin_at_the_centre() -> void:
	var cabins := _of_family("cabin")
	assert_eq(cabins.size(), 1)
	assert_eq(cabins[0].position, layout.cabin_position())


func test_overworld_scene_places_the_compact_workshop_left_and_behind_the_cabin() -> void:
	var scene := OVERWORLD_SCENE.instantiate()
	var generator := scene.get_node("WorldGenerator") as WorldGenerator
	var plan := WorldGenerator.plan_world(generator.params, generator.asset_folders)
	var halls := plan.placements.filter(
		func(placement: AssetPlacement) -> bool: return placement.asset == &"workshop"
	)
	assert_eq(halls.size(), 1)
	if halls.size() == 1:
		var hall: AssetPlacement = halls[0]
		assert_lt(hall.position.x, layout.cabin_position().x)
		assert_lt(hall.position.z, layout.cabin_position().z)
		assert_eq(hall.position.y, params.ground_y)
		assert_eq(hall.quarter_turns, 0)
		var workshop := plan.assets[hall.asset]
		var cabin_size := plan.assets[&"cabin"].bounds().size
		assert_between(workshop.bounds().size.x, cabin_size.x * 1.45, cabin_size.x * 2.0)
		assert_lt(workshop.bounds().size.y, cabin_size.y * 1.2)
		for material in [
			&"plaster", &"terracotta_tile", &"factory_brass", &"window_glow", &"brick"
		]:
			assert_true(workshop.palette.has(material), str(material))
		var door_id := workshop.palette.id_of(&"wood_door")
		for x in [-5, 5]:
			assert_eq(workshop.grid.get_voxel(Vector3i(x, 20, 39)), door_id, "closed gate")
		var area := AssetPlacer.footprint_rect_of(workshop)
		area.position += Vector2i(hall.position.x, hall.position.z)
		for placement in plan.placements:
			if placement.asset == hall.asset:
				continue
			var reach := AssetPlacer.footprint_of(plan.assets[placement.asset])
			var center := Vector2i(placement.position.x, placement.position.z)
			assert_false(area.grow(reach).has_point(center), str(placement.asset))
	scene.free()


## The sheep pen stands right of the cabin, clear of it, and nothing grows inside the fence.
func test_overworld_scene_places_the_sheep_pen_right_of_the_cabin() -> void:
	var scene := OVERWORLD_SCENE.instantiate()
	var generator := scene.get_node("WorldGenerator") as WorldGenerator
	var plan := WorldGenerator.plan_world(generator.params, generator.asset_folders)
	var pens := plan.placements.filter(
		func(placement: AssetPlacement) -> bool: return placement.asset == &"sheep_pen"
	)
	assert_eq(pens.size(), 1)
	if pens.size() == 1:
		var pen: AssetPlacement = pens[0]
		var area := AssetPlacer.footprint_rect_of(plan.assets[pen.asset])
		area.position += Vector2i(pen.position.x, pen.position.z)
		var cabin := AssetPlacer.footprint_rect_of(plan.assets[&"cabin"])
		cabin.position += Vector2i(layout.cabin_position().x, layout.cabin_position().z)
		assert_gt(area.position.x, cabin.end.x + 10, "a walkway between cabin and pen")
		assert_eq(pen.position.y, params.ground_y)
		for placement in plan.placements:
			if placement == pen:
				continue
			var reach := AssetPlacer.footprint_of(plan.assets[placement.asset])
			var center := Vector2i(placement.position.x, placement.position.z)
			assert_false(area.grow(reach).has_point(center), str(placement.asset))
	scene.free()


func test_no_pen_without_offset() -> void:
	assert_eq(_of_family("sheep_pen").size(), 0)


func test_no_tree_or_bush_in_the_river_or_on_the_path() -> void:
	for placement in placements:
		if placement.asset == &"cabin":
			continue
		var reach: int = FOOTPRINTS[placement.asset]
		for step in 8:
			var around := Vector2(reach, 0).rotated(step * TAU / 8.0)
			var spot := Vector2i(
				placement.position.x + roundi(around.x), placement.position.z + roundi(around.y)
			)
			assert_false(
				layout.is_river(spot.x, spot.y), "%s at %s" % [placement.asset, placement.position]
			)
			assert_false(
				layout.is_on_path(spot.x, spot.y),
				"%s at %s" % [placement.asset, placement.position]
			)


func test_trees_do_not_overlap() -> void:
	var oaks := _of_family("oak")
	for first in oaks.size():
		for second in range(first + 1, oaks.size()):
			var a: AssetPlacement = oaks[first]
			var b: AssetPlacement = oaks[second]
			var distance := (
				Vector2(a.position.x - b.position.x, a.position.z - b.position.z).length()
			)
			assert_gte(
				distance,
				(FOOTPRINTS[a.asset] + FOOTPRINTS[b.asset]) * 0.8,
				"%s / %s" % [a.position, b.position]
			)


func test_forest_band_is_denser_than_the_meadow() -> void:
	var in_forest := 0
	var in_meadow := 0
	for oak in _of_family("oak"):
		if layout.forest_strength(oak.position.x, oak.position.z) >= 0.5:
			in_forest += 1
		else:
			in_meadow += 1
	var size := float(params.map_size)
	var meadow_area := pow(size - 2.0 * params.forest_band, 2.0)
	var forest_area := size * size - meadow_area
	assert_gt(in_meadow, 20, "ref3 has oaks all over the meadow")
	assert_gte(in_forest / forest_area, 2.0 * in_meadow / meadow_area)


func test_bushes_are_placed() -> void:
	assert_gte(_of_family("bush").size(), params.bush_count * 0.8)


func test_crowns_stay_on_the_map() -> void:
	for placement in placements:
		var reach: int = FOOTPRINTS[placement.asset]
		assert_between(placement.position.x, reach, params.map_size - reach)
		assert_between(placement.position.z, reach, params.map_size - reach)
		assert_eq(placement.position.y, params.ground_y)


func test_deterministic_per_seed() -> void:
	var again := OverworldPlacer.place(params, layout, FOOTPRINTS)
	assert_eq(again.size(), placements.size())
	for index in placements.size():
		assert_eq(again[index].position, placements[index].position)
	var other := params.duplicate() as OverworldParams
	other.world_seed = 5
	var moved := OverworldPlacer.place(other, OverworldLayout.new(other), FOOTPRINTS)
	assert_ne(moved[5].position, placements[5].position)


static func _keys(list: Array) -> PackedStringArray:
	var keys := PackedStringArray()
	for placement: AssetPlacement in list:
		keys.append("%s@%s/%d" % [placement.asset, placement.position, placement.quarter_turns])
	keys.sort()
	return keys


func _inside(area: Rect2i) -> Array:
	return placements.filter(
		func(placement: AssetPlacement) -> bool:
			return area.has_point(Vector2i(placement.position.x, placement.position.z))
	)


## Streaming asks for one region at a time; it must get exactly what a full placement puts there.
func test_place_in_matches_full_placement() -> void:
	var cabin := layout.cabin_position()
	for area in [
		Rect2i(cabin.x - 200, cabin.z - 200, 256, 256),
		Rect2i(roundi(layout.river_center(900)) - 128, 800, 256, 256),
		Rect2i(0, 0, 256, 256),
	]:
		var alone := OverworldPlacer.place_in(params, layout, FOOTPRINTS, area)
		assert_eq(_keys(alone), _keys(_inside(area)), str(area))


func test_near_oak_bush_survives_area_cut() -> void:
	var cut := 0
	for bush in _of_family("bush"):
		var spot := Vector2i(bush.position.x, bush.position.z)
		var area := Rect2i(spot - Vector2i(2, 2), Vector2i(5, 5))
		var alone := OverworldPlacer.place_in(params, layout, FOOTPRINTS, area)
		assert_true(_keys(alone).has(_keys([bush])[0]), str(bush.position))
		cut += 1
		if cut >= 25:
			break
	assert_gt(cut, 0)


func test_empty_or_outside_area_places_nothing() -> void:
	assert_eq(OverworldPlacer.place_in(params, layout, FOOTPRINTS, Rect2i()).size(), 0)
	var outside := Rect2i(-500, -500, 100, 100)
	assert_eq(OverworldPlacer.place_in(params, layout, FOOTPRINTS, outside).size(), 0)


func test_bush_count_is_roughly_kept() -> void:
	var bushes := _of_family("bush").size()
	assert_between(bushes, roundi(params.bush_count * 0.75), roundi(params.bush_count * 1.25))


static func _real_footprints() -> Dictionary[StringName, int]:
	var footprints: Dictionary[StringName, int] = {}
	var assets := AssetLibrary.load_folder(PlaygroundParams.ASSET_FOLDER, DefaultPalette.build())
	for asset_name in assets:
		footprints[asset_name] = AssetPlacer.footprint_of(assets[asset_name])
	return footprints


## With few bushes a bush cell is wide; its early attempts must see the same oaks in a region
## as in the full map, or bushes pop in and out at region seams.
func test_tiles_match_full_placement_with_few_bushes() -> void:
	var sparse := OverworldParams.new()
	sparse.map_size = 1000
	sparse.forest_band = 110
	sparse.bush_count = 40
	var sparse_layout := OverworldLayout.new(sparse)
	var footprints := _real_footprints()
	var full := OverworldPlacer.place(sparse, sparse_layout, footprints)
	var tiled: Array[AssetPlacement] = []
	for z in range(0, 1000, 250):
		for x in range(0, 1000, 250):
			tiled.append_array(
				OverworldPlacer.place_in(sparse, sparse_layout, footprints, Rect2i(x, z, 250, 250))
			)
	assert_eq(_keys(tiled), _keys(full))


## The real assets are larger than FOOTPRINTS; with them the meadow must still get its
## bushes, about half of them gathered around oaks as in ref3.
func test_real_assets_keep_bush_count_and_clusters() -> void:
	var real := OverworldPlacer.place(params, layout, _real_footprints())
	var oaks := real.filter(
		func(p: AssetPlacement) -> bool: return String(p.asset).begins_with("oak")
	)
	var bushes := real.filter(
		func(p: AssetPlacement) -> bool: return String(p.asset).begins_with("bush")
	)
	assert_gte(bushes.size(), params.bush_count * 0.8)
	var near := 0
	for bush: AssetPlacement in bushes:
		for oak: AssetPlacement in oaks:
			if (
				Vector2(bush.position.x - oak.position.x, bush.position.z - oak.position.z).length()
				<= 46
			):
				near += 1
				break
	assert_gte(float(near) / bushes.size(), 0.5, "share of bushes next to an oak")


## A placed asset the blueprint does not list gets no mesh in a streaming world and vanishes.
## The workshop and pen only appear with their offsets and real bounds, so both are required.
func test_every_placed_asset_is_placeable() -> void:
	var scene_params := OverworldParams.new()
	scene_params.factory_hall_offset = Vector2i(-145, -98)
	scene_params.sheep_pen_offset = Vector2i(145, 0)
	var assets := AssetLibrary.load_folder(PlaygroundParams.ASSET_FOLDER, DefaultPalette.build())
	var bounds: Dictionary[StringName, Rect2i] = {}
	for asset_name in [OverworldPlacer.HALL_ASSET, OverworldPlacer.PEN_ASSET]:
		bounds[asset_name] = AssetPlacer.footprint_rect_of(assets[asset_name])
	var blueprint := OverworldBlueprint.new(scene_params)
	var placeable := blueprint.placeable_assets()
	var names: Array[StringName] = []
	for placement in blueprint.place_assets(_real_footprints(), bounds):
		assert_has(placeable, placement.asset)
		names.append(placement.asset)
	assert_has(names, OverworldPlacer.HALL_ASSET)
	assert_has(names, OverworldPlacer.PEN_ASSET)
	assert_has(names, OverworldPlacer.CABIN_ASSET)


func test_no_bushes_when_bush_count_is_zero() -> void:
	var bare := OverworldParams.new()
	bare.bush_count = 0
	var placed := OverworldPlacer.place(bare, OverworldLayout.new(bare), FOOTPRINTS)
	for placement in placed:
		assert_false(String(placement.asset).begins_with("bush"), str(placement.position))


## The workshop and pen are one ordered list; leaving either out must not move the other, and
## tiling the map must still reproduce the whole.
func test_full_equals_regional_placement_without_workshop() -> void:
	_assert_tiles_match_full(Vector2i.ZERO, Vector2i(145, 0))


func test_full_equals_regional_placement_without_pen() -> void:
	_assert_tiles_match_full(Vector2i(-145, -98), Vector2i.ZERO)


func _assert_tiles_match_full(hall_offset: Vector2i, pen_offset: Vector2i) -> void:
	var landmarks := OverworldParams.new()
	landmarks.map_size = 1000
	landmarks.forest_band = 110
	landmarks.factory_hall_offset = hall_offset
	landmarks.sheep_pen_offset = pen_offset
	var landmark_layout := OverworldLayout.new(landmarks)
	var bounds: Dictionary[StringName, Rect2i] = {
		OverworldPlacer.HALL_ASSET: Rect2i(-60, -40, 120, 80),
		OverworldPlacer.PEN_ASSET: Rect2i(-60, -40, 120, 80),
	}
	var full := OverworldPlacer.place(landmarks, landmark_layout, FOOTPRINTS, bounds)
	var tiled: Array[AssetPlacement] = []
	for z in range(0, 1000, 250):
		for x in range(0, 1000, 250):
			var area := Rect2i(x, z, 250, 250)
			tiled.append_array(
				OverworldPlacer.place_in(landmarks, landmark_layout, FOOTPRINTS, area, bounds)
			)
	assert_eq(_keys(tiled), _keys(full))
	var names := full.map(func(placement: AssetPlacement) -> StringName: return placement.asset)
	assert_eq(names.has(OverworldPlacer.HALL_ASSET), hall_offset != Vector2i.ZERO)
	assert_eq(names.has(OverworldPlacer.PEN_ASSET), pen_offset != Vector2i.ZERO)
