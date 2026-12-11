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
