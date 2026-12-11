@tool
class_name CabinRecipe
extends RefCounted
## A small log cabin for the middle of the ref1 world: grooved horizontal logs whose ends
## stick out at the corners, a steep shingle roof with moss, framed windows and a step in
## front of the door. The front faces +Z; the pivot is the middle of the floor on the ground.

## Half of the wall footprint (x, z); walls run from -HALF to HALF - 1.
const HALF := Vector2i(35, 27)
const WALL := 4
const LOG := 6
const EAVE := 48
const LOG_END := 4
const OVERHANG := 5
const ROOF_SLOPE := 1.2
const ROOF_THICKNESS := 3
const DOOR_CENTER := -12
const DOOR_SIZE := Vector2i(16, 32)
const WINDOW_SIZE := Vector2i(14, 14)
const WINDOW_BOTTOM := 16

var grid := VoxelGrid.new()
var ids: Dictionary[StringName, int] = {}
var moss_noise := FastNoiseLite.new()
var rng := RandomNumberGenerator.new()


func _init(palette: VoxelPalette, variant_seed: int) -> void:
	rng.seed = variant_seed
	moss_noise.seed = variant_seed
	moss_noise.frequency = 0.09
	for material in palette.materials:
		ids[material.name] = palette.id_of(material.name)


func build() -> VoxelGrid:
	_build_walls()
	_build_log_ends()
	_build_gables()
	_build_roof()
	_build_openings()
	_build_step()
	return grid


## Rows inside one log: the top and bottom rows sit one voxel deeper (the groove between
## logs) and are darker, so each log reads as round from a distance.
func _log_id(y: int) -> int:
	var row := y % LOG
	return ids[&"log_dark"] if row == 0 or row == LOG - 1 else ids[&"log"]


func _is_groove(y: int) -> bool:
	var row := y % LOG
	return row == 0 or row == LOG - 1


func _build_walls() -> void:
	for y in EAVE:
		for x in range(-HALF.x, HALF.x):
			for z in range(-HALF.y, HALF.y):
				var depth := mini(
					mini(x + HALF.x, HALF.x - 1 - x), mini(z + HALF.y, HALF.y - 1 - z)
				)
				if depth >= WALL or (depth == 0 and _is_groove(y)):
					continue
				grid.set_voxel(Vector3i(x, y, z), _log_id(y))


## Every second log of each wall runs past the corner, alternating between the two walls
## like notched logs do.
func _build_log_ends() -> void:
	# The top log keeps its ends inside: the roof overhang sits lower than it out there.
	for y in EAVE - LOG:
		var along_x := (y / LOG) % 2 == 0
		for corner_x in [-HALF.x, HALF.x - WALL]:
			for corner_z in [-HALF.y, HALF.y - WALL]:
				var low := Vector3i(corner_x, y, corner_z)
				var reach := Vector3i(LOG_END, 0, 0) if along_x else Vector3i(0, 0, LOG_END)
				var outward := Vector3i(signi(corner_x), 0, signi(corner_z)) * reach
				var start := low + outward.min(Vector3i.ZERO)
				var end := low + Vector3i(WALL - 1, 0, WALL - 1) + outward.max(Vector3i.ZERO)
				var id := ids[&"log_end"] if not _is_groove(y) else ids[&"log_dark"]
				_fill_empty(start, end, id)


func _build_gables() -> void:
	var top := EAVE + ceili(HALF.y * ROOF_SLOPE)
	for y in range(EAVE, top):
		var reach := HALF.y - ceili((y - EAVE) / ROOF_SLOPE)
		for z in range(-reach, reach):
			for x in range(-HALF.x, -HALF.x + WALL):
				grid.set_voxel(Vector3i(x, y, z), _log_id(y))
			for x in range(HALF.x - WALL, HALF.x):
				grid.set_voxel(Vector3i(x, y, z), _log_id(y))


func _build_roof() -> void:
	var half_depth := HALF.y + OVERHANG
	for z in range(-half_depth, half_depth):
		var from_edge := mini(z + half_depth, half_depth - 1 - z)
		var surface := EAVE - roundi(OVERHANG * ROOF_SLOPE) + roundi(from_edge * ROOF_SLOPE)
		var bottom := surface - ROOF_THICKNESS - ceili(ROOF_SLOPE)
		for x in range(-HALF.x - OVERHANG, HALF.x + OVERHANG):
			for y in range(bottom, surface + 1):
				grid.set_voxel(Vector3i(x, y, z), _roof_id(x, y, z, y == surface))


func _roof_id(x: int, y: int, z: int, is_top: bool) -> int:
	if is_top and moss_noise.get_noise_2d(x, z) > 0.25:
		return ids[&"moss_light"] if rng.randf() < 0.3 else ids[&"moss"]
	var course := (y + (x / 4) % 2) % 3 == 0
	return ids[&"roof_shingle_dark"] if course or rng.randf() < 0.15 else ids[&"roof_shingle"]


func _build_openings() -> void:
	var front := HALF.y - 1
	_cut(
		Vector3i(DOOR_CENTER - DOOR_SIZE.x / 2, 0, front - 1), Vector3i(DOOR_SIZE.x, DOOR_SIZE.y, 2)
	)
	_fill(
		Vector3i(DOOR_CENTER - DOOR_SIZE.x / 2, 0, front - 2),
		Vector3i(DOOR_CENTER + DOOR_SIZE.x / 2 - 1, DOOR_SIZE.y - 1, front - 2),
		ids[&"wood_door"]
	)
	_window_in_front(16)
	_window_in_back(0)
	_window_on_side(-HALF.x, 0)
	_window_on_side(HALF.x - 1, 0)


func _window_in_front(center: int) -> void:
	var low := Vector3i(center - WINDOW_SIZE.x / 2, WINDOW_BOTTOM, HALF.y - 1)
	_window(low, Vector3i(1, 0, 0), Vector3i(0, 0, -1))


func _window_in_back(center: int) -> void:
	var low := Vector3i(center - WINDOW_SIZE.x / 2, WINDOW_BOTTOM, -HALF.y)
	_window(low, Vector3i(1, 0, 0), Vector3i(0, 0, 1))


func _window_on_side(x: int, center: int) -> void:
	var low := Vector3i(x, WINDOW_BOTTOM, center - WINDOW_SIZE.x / 2)
	_window(low, Vector3i(0, 0, 1), Vector3i(signi(-x), 0, 0))


## A pale frame flush with the wall and a dark pane one voxel behind it.
func _window(low: Vector3i, along: Vector3i, inward: Vector3i) -> void:
	for step in WINDOW_SIZE.x:
		for rise in WINDOW_SIZE.y:
			var edge := (
				step < 2 or rise < 2 or step >= WINDOW_SIZE.x - 2 or rise >= WINDOW_SIZE.y - 2
			)
			var cross := step == WINDOW_SIZE.x / 2 or rise == WINDOW_SIZE.y / 2
			var surface := low + along * step + Vector3i(0, rise, 0)
			grid.set_voxel(surface, ids[&"log_end"] if edge or cross else 0)
			grid.set_voxel(surface + inward, ids[&"window_frame"])


func _build_step() -> void:
	var left := DOOR_CENTER - DOOR_SIZE.x / 2 - 2
	var right := DOOR_CENTER + DOOR_SIZE.x / 2 + 1
	_fill(Vector3i(left, 0, HALF.y), Vector3i(right, 2, HALF.y + 7), ids[&"log"])
	_fill(Vector3i(left, 3, HALF.y), Vector3i(right, 5, HALF.y + 3), ids[&"log"])
	_fill(Vector3i(left, 2, HALF.y + 7), Vector3i(right, 2, HALF.y + 7), ids[&"log_dark"])


func _cut(low: Vector3i, size: Vector3i) -> void:
	_fill(low, low + size - Vector3i.ONE, 0)


func _fill(low: Vector3i, high: Vector3i, id: int) -> void:
	grid.fill_box(low, high, id)


func _fill_empty(low: Vector3i, high: Vector3i, id: int) -> void:
	for z in range(low.z, high.z + 1):
		for y in range(low.y, high.y + 1):
			for x in range(low.x, high.x + 1):
				if grid.get_voxel(Vector3i(x, y, z)) == 0:
					grid.set_voxel(Vector3i(x, y, z), id)
