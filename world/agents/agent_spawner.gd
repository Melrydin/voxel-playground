class_name AgentSpawner
## Where agents start: sheep inside the pen (or, too many for it, all over the meadow), and
## the villagers' stops: one loop round the cabin and down the path, short loops elsewhere.

## Sheep the pen holds; a bigger herd roams the meadow instead.
const PEN_CAPACITY := 16
## Metres the sheep keep from the fence.
const PEN_INSET := 0.6
## Metres the villagers keep from the cabin's walls.
const WALL_MARGIN := 0.9
const DOOR_STEP := 1.0
const PATH_STOPS: Array[float] = [6.0, 12.0]
const SPAWN_TRIES := 64
const ROUTE_STOPS := 4
const ROUTE_RADIUS := 10.0
const SALT_SPAWN_X := 51
const SALT_SPAWN_Z := 52
const SALT_HEADING := 53
const SALT_JITTER := 54
const SALT_ROUTE := 55


## The sheep's roaming rect inside the pen's fence, in metres; empty without a pen.
static func pen_home(
	placements: Array[AssetPlacement], bounds: Dictionary[StringName, Rect2i], voxel_size: float
) -> Rect2:
	for placement in placements:
		if placement.asset == WalkMap.PEN_ASSET and bounds.has(placement.asset):
			var pivot := Vector2(placement.position.x, placement.position.z) * voxel_size
			var fence := WalkMap.turned_rect(
				bounds[placement.asset], placement.quarter_turns, pivot, voxel_size
			)
			return fence.grow(-PEN_INSET)
	return Rect2()


## The zone round the pen the house loop keeps out of; empty without a pen, so the loop gets no
## pen stops (growing an empty rect would invent one).
static func pen_keepout(home: Rect2) -> Rect2:
	return home.grow(PEN_INSET) if home.has_area() else Rect2()


## How many of `total` villagers each of `bodies` body types gets: the remainder goes to the
## first bodies.
static func split_counts(total: int, bodies: int) -> Array[int]:
	var counts: Array[int] = []
	for body in bodies:
		counts.append(total / bodies + (1 if body < total % bodies else 0))
	return counts


## The house loop as one body walks it: reversed and from the other end, so two bodies meet.
static func loop_order(points: Array[Vector2], reversed: bool) -> Array[Vector2]:
	if not reversed:
		return points
	var turned := points.duplicate()
	turned.reverse()
	var half := turned.size() / 2
	var ordered: Array[Vector2] = []
	ordered.assign(turned.slice(half) + turned.slice(0, half))
	return ordered


static func spawn_sheep(
	herd: Herd, count: int, home: Rect2, walk: WalkMap, world_seed: int
) -> void:
	if home.has_area() and count <= PEN_CAPACITY:
		herd.home = home
		_spawn_in_grid(herd, count, home, world_seed)
	else:
		_spawn_scattered(herd, count, walk, world_seed)


static func _spawn_in_grid(herd: Herd, count: int, home: Rect2, world_seed: int) -> void:
	var columns := maxi(1, ceili(sqrt(count * home.size.x / home.size.y)))
	var rows := ceili(float(count) / columns)
	var cell := home.size / Vector2(columns, rows)
	for index in count:
		var jitter := Vector2(
			WorldHash.unit(world_seed, index, 0, SALT_JITTER) - 0.5,
			WorldHash.unit(world_seed, index, 1, SALT_JITTER) - 0.5
		)
		var slot := Vector2(index % columns, index / columns) + Vector2(0.5, 0.5) + jitter * 0.4
		herd.add(
			home.position + slot * cell, WorldHash.unit(world_seed, index, 0, SALT_HEADING) * TAU
		)


static func _spawn_scattered(herd: Herd, count: int, walk: WalkMap, world_seed: int) -> void:
	var size := walk.cells_per_side * walk.cell_metres
	var index := 0
	var attempt := 0
	while herd.size() < count and attempt < count * SPAWN_TRIES:
		var point := (
			walk.origin
			+ (
				Vector2(
					WorldHash.unit(world_seed, attempt, 0, SALT_SPAWN_X),
					WorldHash.unit(world_seed, attempt, 0, SALT_SPAWN_Z)
				)
				* size
			)
		)
		attempt += 1
		if walk.in_main_region(point):
			herd.add(point, WorldHash.unit(world_seed, index, 0, SALT_HEADING) * TAU)
			index += 1


## The stops of a walk round the cabin, with the hours spread over the day: out of the door,
## down the path, back up and along the pen's side, then round the back.
static func house_route(
	cabin: Rect2, door: Vector2, path: PackedVector2Array, pen: Rect2, walk: WalkMap
) -> Array[Vector3]:
	return with_hours(house_points(cabin, door, path, pen, walk))


static func house_points(
	cabin: Rect2, door: Vector2, path: PackedVector2Array, pen: Rect2, walk: WalkMap
) -> Array[Vector2]:
	var points: Array[Vector2] = [door + Vector2(0.0, DOOR_STEP)]
	points.append_array(_path_stops(door, path))
	var margin := WALL_MARGIN
	points.append(cabin.end + Vector2(margin, margin))
	if pen.has_area():
		var center_z := cabin.get_center().y
		points.append(Vector2((cabin.end.x + pen.position.x) / 2.0, center_z))
		points.append(Vector2(pen.position.x - margin, pen.get_center().y))
	points.append(Vector2(cabin.end.x + margin, cabin.position.y - margin))
	points.append(cabin.position - Vector2(margin, margin))
	points.append(Vector2(cabin.position.x - margin, cabin.end.y + margin))
	return points.filter(func(point: Vector2) -> bool: return walk.is_walkable(point))


static func _path_stops(door: Vector2, path: PackedVector2Array) -> Array[Vector2]:
	var stops: Array[Vector2] = []
	for wanted in PATH_STOPS:
		var best := INF
		var chosen := Vector2.INF
		for point in path:
			var miss := absf(point.distance_to(door) - wanted)
			if miss < best and miss < wanted * 0.5:
				best = miss
				chosen = point
		if chosen != Vector2.INF:
			stops.append(chosen)
	return stops


## A short loop of walkable stops around a hashed spot within reach of center.
static func random_route(
	center: Vector2, reach: float, walk: WalkMap, world_seed: int, villager: int
) -> Array[Vector3]:
	var points: Array[Vector2] = []
	var home := center + _hashed_offset(world_seed, villager, 0) * reach
	for attempt in SPAWN_TRIES:
		var point := home + _hashed_offset(world_seed, villager, attempt + 1) * ROUTE_RADIUS
		if walk.in_main_region(point):
			points.append(point)
			if points.size() == ROUTE_STOPS:
				break
	return with_hours(points)


static func _hashed_offset(world_seed: int, villager: int, attempt: int) -> Vector2:
	return Vector2(
		WorldHash.unit(world_seed, villager, attempt, SALT_ROUTE) * 2.0 - 1.0,
		WorldHash.unit(world_seed, villager, attempt, SALT_ROUTE + 1) * 2.0 - 1.0
	)


## The points as schedule stops, their hours spread evenly over the day from midnight.
static func with_hours(points: Array[Vector2]) -> Array[Vector3]:
	var stops: Array[Vector3] = []
	for index in points.size():
		stops.append(Vector3(points[index].x, points[index].y, 24.0 * index / points.size()))
	return stops
