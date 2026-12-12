@tool
extends CabinRecipe
## A compact half-timbered factory with a front gable over its closed loading gate.

const PORTAL_FRONT := 40
const PORTAL_HALF_WIDTH := 33
const CHIMNEY_CENTER := Vector2i(44, -7)
const CHIMNEY_TOP := 105

var _hall: HallContext


func _init(palette: VoxelPalette, variant_seed: int) -> void:
	super(palette, variant_seed)
	half = Vector2i(68, 32)
	eave = 58
	roof_slope = 1.05
	door_size = Vector2i(42, 40)
	_hall = HallContext.new(grid, palette, Vector3i.ZERO, variant_seed)
	_hall.moss_density = 0.12


func build() -> VoxelGrid:
	CabinProps.build_foundation(self)
	_build_shell()
	_build_portal()
	_build_roofs()
	_build_chimney()
	_build_gear_sign()
	_build_crane()
	_build_boiler()
	return grid


func _build_shell() -> void:
	var front := WallFrame.new(Vector3i(-half.x, 0, half.y - 1), Vector3i.RIGHT, Vector3i.FORWARD)
	var back := WallFrame.new(Vector3i(half.x - 1, 0, -half.y), Vector3i.LEFT, Vector3i.BACK)
	_build_wall(front, half.x * 2, false)
	_build_wall(back, half.x * 2, false)
	_build_wall(
		WallFrame.new(Vector3i(-half.x, 0, -half.y), Vector3i.BACK, Vector3i.RIGHT),
		half.y * 2,
		true
	)
	_build_wall(
		WallFrame.new(Vector3i(half.x - 1, 0, half.y - 1), Vector3i.FORWARD, Vector3i.LEFT),
		half.y * 2,
		true
	)
	for offset in [-46, 46]:
		HallWalls.add_window(_hall, front, half.x + offset, 23, Vector2i(18, 19))
		HallWalls.add_window(_hall, back, half.x + offset, 23, Vector2i(18, 19))


func _build_wall(frame: WallFrame, length: int, gabled: bool) -> void:
	var timber_pattern := func(along: int, y: int) -> int:
		return HallWalls.timber_id(_hall, along, y, length, eave)
	HallWalls.fill_wall(_hall, frame, length, eave, timber_pattern)
	if gabled:
		var pattern := func(along: int, y: int) -> int: return _gable_material(along, y, length)
		HallWalls.fill_gable(_hall, frame, length, eave, roof_slope, pattern)
		HallWalls.add_window(_hall, frame, length / 2, 24, Vector2i(18, 18))


func _gable_material(along: int, y: int, width: int) -> int:
	var edge := mini(along, width - 1 - along)
	var top := eave + floori(edge * roof_slope)
	if y < eave + 4 or y >= top - 4 or absi(along - width / 2) < 2:
		return ids[&"timber"]
	return ids[&"plaster"]


func _build_portal() -> void:
	var front := PORTAL_FRONT
	_fill(
		Vector3i(-28, 0, half.y), Vector3i(27, FOUNDATION - 1, front + 1), ids[&"foundation_stone"]
	)
	_fill(Vector3i(-28, FOUNDATION, half.y), Vector3i(27, eave - 1, front - 1), ids[&"plaster"])
	var face := WallFrame.new(
		Vector3i(-PORTAL_HALF_WIDTH, 0, front), Vector3i.RIGHT, Vector3i.FORWARD
	)
	var width := PORTAL_HALF_WIDTH * 2
	var pattern := func(along: int, y: int) -> int: return _gable_material(along, y, width)
	HallWalls.fill_gable(_hall, face, width, eave, roof_slope, pattern)
	for x in [-25, 21]:
		_fill(Vector3i(x, FOUNDATION, half.y), Vector3i(x + 3, 54, front + 1), ids[&"timber"])
	_fill(Vector3i(-25, 44, half.y), Vector3i(24, 49, front + 1), ids[&"timber"])
	_fill(Vector3i(-28, 54, half.y), Vector3i(27, eave - 1, front + 1), ids[&"timber"])
	_build_gate()
	CabinProps.build_lantern(grid, ids, Vector3i(-29, 21, front))
	CabinProps.build_lantern(grid, ids, Vector3i(26, 21, front))


func _build_gate() -> void:
	var front := PORTAL_FRONT - 1
	var half_width := door_size.x / 2
	var top := FOUNDATION + door_size.y - 1
	for x in range(-half_width, half_width):
		var batten := x == -1 or x == 0 or posmod(x, 6) == 0
		var material := &"timber" if batten else &"wood_door"
		_fill(Vector3i(x, FOUNDATION, front - 1), Vector3i(x, top, front), ids[material])
	for side in [-1, 1]:
		_brace_gate_leaf(side, front + 1, half_width)


func _brace_gate_leaf(side: int, front: int, half_width: int) -> void:
	var outside := side * (half_width - 2)
	var inside := side * 2
	var brace_bottom := FOUNDATION + 6
	var brace_top := FOUNDATION + door_size.y - 9
	var timber := ids[&"timber"]
	for y in [brace_bottom, brace_top]:
		_fill(
			Vector3i(mini(inside, outside), y, front),
			Vector3i(maxi(inside, outside), y + 2, front),
			timber
		)
	for step in range(half_width - 3):
		var x := inside + side * step
		var y := roundi(lerpf(brace_bottom, brace_top, float(step) / (half_width - 4)))
		_fill(Vector3i(x, y, front), Vector3i(x, y + 2, front), timber)


func _build_roofs() -> void:
	var main := HallRoofs.RoofSpec.new(
		Vector3i(-half.x, 0, -half.y), Vector3i.RIGHT, Vector3i.BACK, half * 2, eave, roof_slope
	)
	var portal := HallRoofs.RoofSpec.new(
		Vector3i(-PORTAL_HALF_WIDTH, 0, 0),
		Vector3i.BACK,
		Vector3i.RIGHT,
		Vector2i(PORTAL_FRONT + 1, PORTAL_HALF_WIDTH * 2),
		eave,
		roof_slope
	)
	for spec in [main, portal]:
		spec.overhang = 5
		spec.tile = &"terracotta_tile"
		spec.dark_tile = &"terracotta_dark"
		spec.tile_edge = &"terracotta_edge"
		HallRoofs.build_gable_roof(_hall, spec)


func _build_chimney() -> void:
	var center := CHIMNEY_CENTER
	for y in range(73, CHIMNEY_TOP):
		for z in range(center.y - 5, center.y + 6):
			for x in range(center.x - 6, center.x + 7):
				grid.set_voxel(Vector3i(x, y, z), HallWalls.brick_id(_hall, x + z, y))
	_fill(
		Vector3i(center.x - 7, CHIMNEY_TOP - 2, center.y - 6),
		Vector3i(center.x + 7, CHIMNEY_TOP, center.y + 6),
		ids[&"brick_dark"]
	)
	_cut(Vector3i(center.x - 3, CHIMNEY_TOP - 5, center.y - 2), Vector3i(7, 6, 5))


func _build_gear_sign() -> void:
	var face := PORTAL_FRONT + 2
	var center_y := 72
	_fill(Vector3i(-10, center_y - 10, face - 2), Vector3i(10, center_y + 10, face), ids[&"timber"])
	for y in range(-10, 11):
		for x in range(-10, 11):
			var radius_squared := x * x + y * y
			var tooth := cos(atan2(y, x) * 8.0) > 0.28
			if radius_squared < 8 or radius_squared > 100 or (radius_squared > 62 and not tooth):
				continue
			_fill(
				Vector3i(x, center_y + y, face + 1),
				Vector3i(x, center_y + y, face + 2),
				ids[&"factory_brass"]
			)


func _build_crane() -> void:
	var timber := ids[&"timber"]
	var wood := ids[&"log"]
	_fill(Vector3i(-57, 0, 42), Vector3i(-49, 3, 50), ids[&"foundation_stone"])
	_fill(Vector3i(-55, 4, 44), Vector3i(-51, 72, 48), timber)
	_fill(Vector3i(-72, 69, 43), Vector3i(-48, 73, 49), wood)
	for step in 19:
		var x := -70 + step
		var height := 68 - step
		_fill(Vector3i(x, height - 2, 44), Vector3i(x, height + 1, 47), timber)
	_fill(Vector3i(-69, 54, 46), Vector3i(-69, 68, 47), ids[&"factory_iron"])
	_fill(Vector3i(-69, 51, 46), Vector3i(-66, 54, 47), ids[&"factory_brass"])


func _build_boiler() -> void:
	var copper := ids[&"factory_copper"]
	_fill(Vector3i(39, 0, 36), Vector3i(65, 4, 50), ids[&"foundation_stone_dark"])
	for x in range(36, 67):
		var band := x in [36, 37, 45, 46, 56, 57, 65, 66]
		var material := copper if band else ids[&"factory_iron"]
		for y in range(-11, 12):
			for z in range(-11, 12):
				if y * y + z * z <= 121:
					grid.set_voxel(Vector3i(x, 14 + y, 42 + z), material)
	_fill(Vector3i(55, 23, 40), Vector3i(59, 43, 44), copper)
	_fill(Vector3i(55, 41, 28), Vector3i(59, 45, 44), copper)
	_fill(Vector3i(64, 10, 40), Vector3i(69, 14, 54), copper)
	_fill(Vector3i(65, 3, 50), Vector3i(69, 12, 54), copper)
