@tool
class_name HallDetails
## Small things around the hall: woodshed, ivy, lanterns, steps, flower boxes, bushes.

const LANTERN_HEIGHT := 70
const FLOWERS: Array[StringName] = [&"flower_red", &"flower_white", &"flower_red", &"flower_yellow"]


## Open lean-to against the west wall with a stacked woodpile under it.
static func build_woodshed(context: HallContext, z_range: Vector2i, depth: int) -> void:
	for post_z in [z_range.x, (z_range.x + z_range.y) / 2, z_range.y - 4]:
		var low := context.origin + Vector3i(-depth, 0, post_z)
		context.grid.fill_box(low, low + Vector3i(3, 58, 3), context.id(&"timber"))
	for x in range(-depth - 4, 0):
		var roof_y := 70 - floori((-x) * 25.0 / depth)
		for z in range(z_range.x - 4, z_range.y + 4):
			context.grid.fill_box(
				context.origin + Vector3i(x, roof_y - 2, z),
				context.origin + Vector3i(x, roof_y, z),
				context.id(&"slate")
			)
	_build_woodpile(context, Vector2i(-depth + 4, -4), Vector2i(z_range.x + 6, z_range.y - 6))


static func _build_woodpile(context: HallContext, x_range: Vector2i, z_range: Vector2i) -> void:
	for log_x in range(x_range.x, x_range.y, 4):
		for log_y in range(0, 44, 4):
			var stack_top := 30 + context.cell_roll(log_x, 991) % 14
			if log_y >= stack_top:
				continue
			var id := (
				context.id(&"bark")
				if context.cell_roll(log_x, log_y) < 30
				else context.id(&"firewood")
			)
			var low := context.origin + Vector3i(log_x, log_y, z_range.x)
			context.grid.fill_box(low, low + Vector3i(3, 3, z_range.y - z_range.x), id)


## Vines climbing a brick wall from the plinth, one voxel in front of it; they stop at openings.
static func grow_ivy(context: HallContext, frame: WallFrame, length: int) -> void:
	var starts := roundi(length * context.params.ivy_density * 0.05)
	for i in starts:
		var along := context.rng.randi_range(4, length - 5)
		var height := context.rng.randi_range(30, 90)
		_grow_vine(context, frame, along, height)


static func _grow_vine(context: HallContext, frame: WallFrame, along: int, height: int) -> void:
	for y in range(HallWalls.PLINTH_HEIGHT, HallWalls.PLINTH_HEIGHT + height):
		if context.grid.get_voxel(context.origin + frame.at(along, 0, y)) == 0:
			return
		if context.rng.randf() < 0.3:
			along += context.rng.randi_range(-1, 1)
		var id := context.id(&"ivy_dark") if context.rng.randf() < 0.35 else context.id(&"ivy")
		context.grid.set_voxel(context.origin + frame.at(along, -1, y), id)
		if context.rng.randf() < 0.35:
			_add_leaf(context, frame, along + context.rng.randi_range(-2, 2), y)


static func _add_leaf(context: HallContext, frame: WallFrame, along: int, height: int) -> void:
	if context.grid.get_voxel(context.origin + frame.at(along, 0, height)) == 0:
		return
	var depth := -2 if context.rng.randf() < 0.25 else -1
	context.grid.set_voxel(context.origin + frame.at(along, depth, height), context.id(&"ivy"))


## Wall lantern: glowing 3×4×3 box hanging from a timber arm. Returns its centre (local).
static func add_lantern(context: HallContext, frame: WallFrame, along: int) -> Vector3i:
	for depth in range(-4, -1):
		for y in range(LANTERN_HEIGHT, LANTERN_HEIGHT + 4):
			for offset in range(-1, 2):
				context.grid.set_voxel(
					context.origin + frame.at(along + offset, depth, y), context.id(&"lantern_glow")
				)
	for depth in range(-4, 0):
		context.grid.set_voxel(
			context.origin + frame.at(along, depth, LANTERN_HEIGHT + 4), context.id(&"timber")
		)
		context.grid.set_voxel(
			context.origin + frame.at(along, depth, LANTERN_HEIGHT + 5), context.id(&"timber")
		)
	return frame.at(along, -3, LANTERN_HEIGHT + 1)


static func add_steps(context: HallContext, frame: WallFrame, center: int, width: int) -> void:
	for step in 3:
		var reach := 9 - step * 3
		for along in range(center - width / 2 - 2, center + width / 2 + 2):
			for depth in range(-reach, 0):
				context.grid.set_voxel(
					context.origin + frame.at(along, depth, step), context.id(&"stone_step")
				)


static func add_flower_box(
	context: HallContext, frame: WallFrame, center: int, bottom: int
) -> void:
	for along in range(center - 14, center + 14):
		for depth in range(-3, 0):
			for y in range(bottom - 4, bottom):
				context.grid.set_voxel(
					context.origin + frame.at(along, depth, y), context.id(&"firewood")
				)
			if context.cell_roll(along, depth) < 65:
				var flower: StringName = FLOWERS[
					context.cell_roll(along * 3, depth) % FLOWERS.size()
				]
				context.grid.set_voxel(
					context.origin + frame.at(along, depth, bottom), context.id(flower)
				)
			else:
				context.grid.set_voxel(
					context.origin + frame.at(along, depth, bottom), context.id(&"leaves")
				)


## Small bushes along a wall, skipping the given along-ranges (doors, paths).
static func add_bushes(
	context: HallContext, frame: WallFrame, length: int, skip: Array[Vector2i]
) -> void:
	for i in 7:
		var along := context.rng.randi_range(10, length - 10)
		if skip.any(
			func(span: Vector2i) -> bool: return along > span.x - 12 and along < span.y + 12
		):
			continue
		var center := Vector3(context.origin + frame.at(along, -8, 4))
		var radii := Vector3(context.rng.randf_range(8, 13), context.rng.randf_range(5, 9), 7)
		var id := context.id(&"leaves_dark") if i % 2 == 0 else context.id(&"leaves")
		context.grid.fill_ellipsoid(center, radii, id, true)
