@tool
class_name HallBuilder
## The Dungeon-Factory factory hall (docs/references/factory_hall_sprite.png) as voxels.
## Local origin = rear-left-bottom corner of the main building on the ground line; the
## front faces +Z. Main building 400 × 160, eave 100; half-timbered wing 120 × 180 to the
## east, eave 120; woodshed to the west; chimney top 280 above ground.

const MAIN := Vector2i(400, 160)
const MAIN_EAVE := 100
const WING := Vector2i(120, 180)
const WING_EAVE := 120
const WING_SLOPE := 1.25
const SHED_DEPTH := 60
const CHIMNEY_CENTER := Vector2i(140, 50)
const CHIMNEY_HEIGHT := 280
const GATE_CENTER := 200
const GATE_SIZE := Vector2i(80, 90)
const WINDOW_SIZE := Vector2i(24, 32)
const WING_DOOR := 30
const FOOTPRINT_LEFT := -SHED_DEPTH - 4
const FOOTPRINT_SIZE := Vector2i(MAIN.x + WING.x + SHED_DEPTH + 12, WING.y + 18)


static func layout(params: DioramaParams) -> Dictionary:
	var origin := _origin(params)
	var door := origin + Vector3i(GATE_CENTER, 0, MAIN.y)
	var path_width := GATE_SIZE.x + 20
	var path := Rect2i(door.x - path_width / 2, door.z, path_width, params.island_size - door.z)
	var lanterns: Array[Vector3i] = []
	for along in [GATE_CENTER - GATE_SIZE.x / 2 - 12, GATE_CENTER + GATE_SIZE.x / 2 + 12]:
		lanterns.append(origin + _main_front().at(along, -3, HallDetails.LANTERN_HEIGHT + 1))
	return {
		"origin": origin,
		"footprint":
		Rect2i(origin.x + FOOTPRINT_LEFT, origin.z - 8, FOOTPRINT_SIZE.x, FOOTPRINT_SIZE.y),
		"door_center": door,
		"path_rect": path,
		"lanterns": lanterns,
		"chimney_top": params.ground_y + CHIMNEY_HEIGHT,
	}


static func build(grid: VoxelGrid, palette: VoxelPalette, params: DioramaParams) -> void:
	var context := HallContext.new(grid, palette, params, _origin(params))
	_build_main_building(context)
	_build_wing(context)
	_build_roofs(context)
	_build_openings(context)
	_build_details(context)


static func _origin(params: DioramaParams) -> Vector3i:
	var x := (params.island_size - FOOTPRINT_SIZE.x) / 2 - FOOTPRINT_LEFT
	var z := roundi(params.island_size * 0.4) - FOOTPRINT_SIZE.y / 2 + 8
	return Vector3i(x, params.ground_y, z)


static func _main_front() -> WallFrame:
	return WallFrame.new(Vector3i(0, 0, MAIN.y - 1), Vector3i(1, 0, 0), Vector3i(0, 0, -1))


static func _main_back() -> WallFrame:
	return WallFrame.new(Vector3i(MAIN.x - 1, 0, 0), Vector3i(-1, 0, 0), Vector3i(0, 0, 1))


static func _main_west() -> WallFrame:
	return WallFrame.new(Vector3i(0, 0, 0), Vector3i(0, 0, 1), Vector3i(1, 0, 0))


static func _main_east() -> WallFrame:
	return WallFrame.new(
		Vector3i(MAIN.x - 1, 0, MAIN.y - 1), Vector3i(0, 0, -1), Vector3i(-1, 0, 0)
	)


static func _wing_front() -> WallFrame:
	return WallFrame.new(Vector3i(MAIN.x, 0, WING.y - 1), Vector3i(1, 0, 0), Vector3i(0, 0, -1))


static func _wing_back() -> WallFrame:
	return WallFrame.new(Vector3i(MAIN.x + WING.x - 1, 0, 0), Vector3i(-1, 0, 0), Vector3i(0, 0, 1))


static func _wing_east() -> WallFrame:
	return WallFrame.new(
		Vector3i(MAIN.x + WING.x - 1, 0, WING.y - 1), Vector3i(0, 0, -1), Vector3i(-1, 0, 0)
	)


static func _build_main_building(context: HallContext) -> void:
	var brick := func(along: int, y: int) -> int: return HallWalls.brick_id(context, along, y)
	HallWalls.fill_wall(context, _main_front(), MAIN.x, MAIN_EAVE, brick)
	HallWalls.fill_wall(context, _main_back(), MAIN.x, MAIN_EAVE, brick)
	HallWalls.fill_wall(context, _main_west(), MAIN.y, MAIN_EAVE, brick)
	HallWalls.fill_wall(context, _main_east(), MAIN.y, MAIN_EAVE, brick)
	HallWalls.fill_gable(context, _main_west(), MAIN.y, MAIN_EAVE, 1.0, brick)
	HallWalls.fill_gable(context, _main_east(), MAIN.y, MAIN_EAVE, 1.0, brick)


static func _build_wing(context: HallContext) -> void:
	var across := func(along: int, y: int) -> int:
		return HallWalls.timber_id(context, along, y, WING.x, WING_EAVE)
	var lengthwise := func(along: int, y: int) -> int:
		return HallWalls.timber_id(context, along, y, WING.y, WING_EAVE)
	HallWalls.fill_wall(context, _wing_front(), WING.x, WING_EAVE, across)
	HallWalls.fill_wall(context, _wing_back(), WING.x, WING_EAVE, across)
	HallWalls.fill_wall(context, _wing_east(), WING.y, WING_EAVE, lengthwise)
	var west := WallFrame.new(Vector3i(MAIN.x, 0, 0), Vector3i(0, 0, 1), Vector3i(1, 0, 0))
	HallWalls.fill_wall(context, west, WING.y, WING_EAVE, lengthwise)
	HallWalls.fill_gable(context, _wing_front(), WING.x, WING_EAVE, WING_SLOPE, across)
	HallWalls.fill_gable(context, _wing_back(), WING.x, WING_EAVE, WING_SLOPE, across)


static func _build_roofs(context: HallContext) -> void:
	var main_spec := HallRoofs.RoofSpec.new(
		Vector3i.ZERO, Vector3i(1, 0, 0), Vector3i(0, 0, 1), MAIN, MAIN_EAVE, 1.0
	)
	HallRoofs.build_gable_roof(context, main_spec)
	var wing_corner := Vector3i(MAIN.x, 0, 0)
	var wing_size := Vector2i(WING.y, WING.x)
	var wing_spec := HallRoofs.RoofSpec.new(
		wing_corner, Vector3i(0, 0, 1), Vector3i(1, 0, 0), wing_size, WING_EAVE, WING_SLOPE
	)
	HallRoofs.build_gable_roof(context, wing_spec)
	HallRoofs.build_dormer(context, 318, MAIN.y - 10, 28, 38)
	HallRoofs.build_chimney(context, CHIMNEY_CENTER, MAIN_EAVE, CHIMNEY_HEIGHT)


static func _build_openings(context: HallContext) -> void:
	var front := _main_front()
	HallWalls.add_door(context, front, GATE_CENTER, 0, GATE_SIZE)
	for center in [50, 110, 290, 350]:
		HallWalls.add_window(context, front, center, 40, WINDOW_SIZE)
	for center in [60, 200, 340]:
		HallWalls.add_window(context, _main_back(), center, 40, WINDOW_SIZE)
	for center in [40, 80, 120]:
		HallWalls.add_window(context, _main_west(), center, 40, WINDOW_SIZE)
	for center in [40, 90, 140]:
		HallWalls.add_window(context, _wing_east(), center, 40, WINDOW_SIZE)
	var wing_front := _wing_front()
	HallWalls.add_door(context, wing_front, WING_DOOR, 3, Vector2i(30, 60))
	for center in [70, 100]:
		HallWalls.add_window(context, wing_front, center, 40, WINDOW_SIZE)
	HallWalls.add_window(context, wing_front, WING.x / 2, 140, Vector2i(20, 24))


static func _build_details(context: HallContext) -> void:
	HallDetails.build_woodshed(context, Vector2i(20, 150), SHED_DEPTH)
	HallDetails.grow_ivy(context, _main_front(), MAIN.x)
	HallDetails.grow_ivy(context, _main_west(), MAIN.y)
	HallDetails.grow_ivy(context, _main_back(), MAIN.x)
	for along in [GATE_CENTER - GATE_SIZE.x / 2 - 12, GATE_CENTER + GATE_SIZE.x / 2 + 12]:
		HallDetails.add_lantern(context, _main_front(), along)
	var wing_front := _wing_front()
	HallDetails.add_steps(context, wing_front, WING_DOOR, 30)
	for center in [70, 100]:
		HallDetails.add_flower_box(context, wing_front, center, 38)
	var gate_span := Vector2i(GATE_CENTER - GATE_SIZE.x / 2, GATE_CENTER + GATE_SIZE.x / 2)
	HallDetails.add_bushes(context, _main_front(), MAIN.x, [gate_span] as Array[Vector2i])
