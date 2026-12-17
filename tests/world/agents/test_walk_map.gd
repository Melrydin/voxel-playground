extends GutTest
## Agents ask the walk map before every step, so whatever it lets through is where sheep
## and villagers end up: in the river, inside the cabin or through the pen's fence.


class RiverBlueprint:
	extends WorldBlueprint

	## A river strip 2 m wide at x = 4..6 m (voxels 80..120).
	func is_walkable_ground(x: int, _z: int) -> bool:
		return x < 80 or x >= 120

	## A path sunk one voxel along z = 0..1 m.
	func ground_height(_x: int, z: int) -> int:
		return 39 if z < 20 else 40


class SmallParams:
	extends WorldParams

	func world_size() -> int:
		return 400

	func create_blueprint() -> WorldBlueprint:
		return RiverBlueprint.new()


func _map(placements: Array[AssetPlacement], bounds: Dictionary[StringName, Rect2i]) -> WalkMap:
	var params := SmallParams.new()
	return WalkMap.from_world(params.create_blueprint(), placements, bounds, params)


func test_walk_map_blocks_river_and_map_edge() -> void:
	var walk := _map([], {})
	assert_true(walk.is_walkable(Vector2(2, 10)))
	assert_false(walk.is_walkable(Vector2(5, 10)))
	assert_false(walk.is_walkable(Vector2(-0.1, 10)))
	assert_false(walk.is_walkable(Vector2(20.1, 10)))


func test_walk_map_blocks_footprints() -> void:
	var cabin := AssetPlacement.new(&"cabin", Vector3i(300, 40, 200), 0)
	var bounds: Dictionary[StringName, Rect2i] = {&"cabin": Rect2i(-40, -30, 80, 60)}
	var walk := _map([cabin], bounds)
	assert_false(walk.is_walkable(Vector2(15, 10)), "inside the cabin")
	assert_false(walk.is_walkable(Vector2(16.8, 11.2)), "near the cabin's corner")
	assert_true(walk.is_walkable(Vector2(15, 12)), "in front of the cabin")


func test_quarter_turn_swaps_the_footprint() -> void:
	var cabin := AssetPlacement.new(&"cabin", Vector3i(300, 40, 200), 1)
	var bounds: Dictionary[StringName, Rect2i] = {&"cabin": Rect2i(-40, -30, 80, 60)}
	var walk := _map([cabin], bounds)
	assert_false(walk.is_walkable(Vector2(15, 11.8)))
	assert_true(walk.is_walkable(Vector2(16.8, 10)))


func test_pen_blocks_only_its_fence() -> void:
	var pen := AssetPlacement.new(WalkMap.PEN_ASSET, Vector3i(300, 40, 200), 0)
	var bounds: Dictionary[StringName, Rect2i] = {WalkMap.PEN_ASSET: Rect2i(-60, -40, 120, 80)}
	var walk := _map([pen], bounds)
	assert_true(walk.is_walkable(Vector2(15, 10)), "inside the pen")
	assert_false(walk.is_walkable(Vector2(12.1, 10)), "on the fence")
	assert_true(walk.is_walkable(Vector2(11, 10)), "outside the pen")


func test_trees_block_only_near_the_trunk() -> void:
	var oak := AssetPlacement.new(&"oak_1", Vector3i(300, 40, 200), 0)
	var bounds: Dictionary[StringName, Rect2i] = {&"oak_1": Rect2i(-60, -60, 120, 120)}
	var walk := _map([oak], bounds)
	assert_false(walk.is_walkable(Vector2(15, 10)))
	assert_true(walk.is_walkable(Vector2(17, 10)), "under the crown")


func test_astar_avoids_blocked_cells() -> void:
	var walk := _map([], {})
	var astar := walk.to_astar()
	assert_true(astar.is_point_solid(walk.cell_of(Vector2(5, 10))))
	assert_false(astar.is_point_solid(walk.cell_of(Vector2(2, 10))))


## Agents read their height every frame; sampling the path noise per agent cost 5 ms at 500.
func test_ground_heights_are_sampled_once() -> void:
	var walk := _map([], {})
	assert_almost_eq(walk.height_at(Vector2(2, 10)), 2.0, 0.0001)
	assert_almost_eq(walk.height_at(Vector2(2, 0.4)), 1.95, 0.0001)
	assert_almost_eq(walk.height_at(Vector2(-3, 10)), 0.0, 0.0001, "off the map")


## Inside the pen is walkable but closed in; villager stops there could never be reached.
func test_closed_in_cells_are_not_in_the_main_region() -> void:
	var walk := WalkMap.new(0.5, 20.0)
	walk.block_outline(Rect2(12, 2, 6, 6), 0.3)
	assert_true(walk.is_walkable(Vector2(15, 5)))
	assert_false(walk.in_main_region(Vector2(15, 5)), "inside the fence")
	assert_true(walk.in_main_region(Vector2(4, 15)))
	assert_false(walk.in_main_region(Vector2(12.1, 5)), "on the fence")


func test_walkable_segment_does_not_skip_a_blocked_corner() -> void:
	var walk := WalkMap.new(0.5, 5.0)
	walk.block_rect(Rect2(1, 1, 0.5, 0.5))
	assert_false(walk.is_walkable_segment(Vector2(0.8, 1.27), Vector2(1.8, 2.38)))
	assert_true(walk.is_walkable_segment(Vector2(0.8, 1.4), Vector2(1.8, 2.38)))
