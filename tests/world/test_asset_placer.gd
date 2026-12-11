extends GutTest
## Placement decides the look of the whole island; these pin the rules that keep crowns on
## the island, the cabin free and the forest dense like ref1.

const FOOTPRINTS: Dictionary[StringName, int] = {
	&"pine_1": 34,
	&"pine_2": 37,
	&"pine_3": 41,
	&"pine_4": 48,
	&"pine_5": 52,
	&"pine_6": 55,
	&"birch_1": 19,
	&"birch_2": 19,
	&"oak_1": 19,
	&"oak_2": 23,
	&"oak_3": 27,
	&"bush_1": 9,
	&"bush_2": 13,
	&"bush_3": 19,
	&"cabin": 40,
}

var params: DioramaParams
var layout: WorldLayout
var placements: Array[AssetPlacement]


func before_each() -> void:
	params = DioramaParams.new()
	layout = WorldLayout.new(params)
	placements = AssetPlacer.place(params, layout, FOOTPRINTS)


func _of_family(prefix: String) -> Array[AssetPlacement]:
	return placements.filter(
		func(placement: AssetPlacement) -> bool: return String(placement.asset).begins_with(prefix)
	)


func test_exactly_one_cabin_at_the_layout_spot() -> void:
	var cabins := _of_family("cabin")
	assert_eq(cabins.size(), 1)
	assert_eq(cabins[0].position, layout.cabin_position())


func test_pines_only_in_forest() -> void:
	for pine in _of_family("pine"):
		assert_gte(
			layout.forest_strength(pine.position.x, pine.position.z), 0.5, str(pine.position)
		)


## Dense like ref1, but the pines are most of the frame's triangles: fewer than at spacing 38.
func test_dense_forest() -> void:
	assert_between(_of_family("pine").size(), 150, 240)


func test_birches_and_bushes_placed() -> void:
	assert_eq(_of_family("birch").size(), params.birch_count)
	assert_eq(_of_family("bush").size(), params.bush_count)


## The round summer oaks frame the meadow: they stand where forest and meadow meet.
func test_oaks_placed_at_the_forest_edge() -> void:
	var oaks := _of_family("oak")
	assert_eq(oaks.size(), params.oak_count)
	for oak in oaks:
		assert_between(
			layout.forest_strength(oak.position.x, oak.position.z), 0.2, 0.5, str(oak.position)
		)


func test_crowns_stay_on_island() -> void:
	for placement in placements:
		var reach := FOOTPRINTS[placement.asset]
		var position := placement.position
		var inside := (
			position.x - reach >= 0
			and position.z - reach >= 0
			and position.x + reach <= params.island_size
			and position.z + reach <= params.island_size
		)
		assert_true(inside, "%s at %s" % [placement.asset, position])


func test_clearing_around_cabin() -> void:
	var cabin := layout.cabin_position()
	for placement in placements:
		if placement.asset == &"cabin" or String(placement.asset).begins_with("bush"):
			continue
		var distance := (
			Vector2(placement.position.x - cabin.x, placement.position.z - cabin.z).length()
		)
		var allowed := layout.clearing_radius() + FOOTPRINTS[placement.asset]
		if String(placement.asset).begins_with("birch"):
			allowed = FOOTPRINTS[&"cabin"] + FOOTPRINTS[placement.asset]
		assert_gte(distance, float(allowed), "%s at %s" % [placement.asset, placement.position])


func test_everything_stands_on_the_ground_with_quarter_turns() -> void:
	for placement in placements:
		assert_eq(placement.position.y, params.ground_y)
		assert_between(placement.quarter_turns, 0, 3)


func test_deterministic_per_seed() -> void:
	var again := AssetPlacer.place(params, layout, FOOTPRINTS)
	assert_eq(again.size(), placements.size())
	for index in placements.size():
		assert_eq(again[index].position, placements[index].position)
		assert_eq(again[index].asset, placements[index].asset)
	var other := params.duplicate() as DioramaParams
	other.world_seed = 7
	var moved := AssetPlacer.place(other, WorldLayout.new(other), FOOTPRINTS)
	assert_ne(moved[5].position, placements[5].position)


func test_footprint_of_asset_is_its_widest_reach() -> void:
	var asset := VoxelAsset.new()
	asset.grid.set_voxel(Vector3i(-3, 0, 0), 1)
	asset.grid.set_voxel(Vector3i(0, 9, 7), 1)
	assert_eq(AssetPlacer.footprint_of(asset), 8)


## A broken or missing asset file must not leave needle spots without a tree.
func test_only_assets_with_a_footprint_are_placed() -> void:
	var only_some: Dictionary[StringName, int] = {&"pine_2": 37, &"bush_1": 9}
	var result := AssetPlacer.place(params, layout, only_some)
	assert_gt(result.size(), 0)
	for placement in result:
		assert_true(only_some.has(placement.asset), str(placement.asset))
