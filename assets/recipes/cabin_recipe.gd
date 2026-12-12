@tool
class_name CabinRecipe
extends RefCounted
## A small log cabin for the middle of the ref1 world: grooved horizontal logs whose ends
## stick out at the corners on a stone plinth, a hipped slate roof with moss and a chimney, framed windows
## with sills and stone stairs up to the door. The front faces +Z; the pivot is the middle of the floor on the ground.

## Half of the wall footprint (x, z); walls run from -HALF to HALF - 1.
const HALF := Vector2i(35, 27)
const WALL := 4
const LOG := 6
const FOUNDATION := 4
const EAVE := 52
const STAIRS_DEPTH := 7
const LOG_END := 4
const OVERHANG := 5
const ROOF_SLOPE := 1.5
const ROOF_THICKNESS := 3
const DOOR_CENTER := -12
const DOOR_SIZE := Vector2i(16, 32)
const WINDOW_SIZE := Vector2i(14, 14)
const WINDOW_BOTTOM := 16

var grid := VoxelGrid.new()
var ids: Dictionary[StringName, int] = {}
var moss_noise := FastNoiseLite.new()
var rng := RandomNumberGenerator.new()
var half := HALF
var eave := EAVE
var roof_slope := ROOF_SLOPE
var door_center := DOOR_CENTER
var door_size := DOOR_SIZE


func _init(palette: VoxelPalette, variant_seed: int) -> void:
	rng.seed = variant_seed
	moss_noise.seed = variant_seed
	moss_noise.frequency = 0.09
	for material in palette.materials:
		ids[material.name] = palette.id_of(material.name)


func build() -> VoxelGrid:
	CabinProps.build_foundation(self)
	_build_walls()
	_build_log_ends()
	CabinRoof.build(self)
	_build_openings()
	CabinProps.build_stairs(self)
	_build_props()
	return grid


func _build_props() -> void:
	CabinProps.build_lantern(grid, ids, CabinProps.LANTERN_AT)
	CabinProps.build_bench(grid, ids, CabinProps.BENCH_AT, CabinProps.BENCH_LENGTH)
	CabinProps.build_woodpile(grid, ids, rng, CabinProps.WOODPILE_AT)


## Rows inside one log: the top and bottom rows sit one voxel deeper (the groove between
## logs) and are darker, so each log reads as round from a distance.
func _log_id(y: int) -> int:
	return ids[&"log_dark"] if _is_groove(y) else ids[&"log"]


func _is_groove(y: int) -> bool:
	var row := (y - FOUNDATION) % LOG
	return row == 0 or row == LOG - 1


func _build_walls() -> void:
	for y in range(FOUNDATION, eave):
		for x in range(-half.x, half.x):
			for z in range(-half.y, half.y):
				var depth := mini(
					mini(x + half.x, half.x - 1 - x), mini(z + half.y, half.y - 1 - z)
				)
				if depth >= WALL or (depth == 0 and _is_groove(y)):
					continue
				grid.set_voxel(Vector3i(x, y, z), _log_id(y))


## Every second log of each wall runs past the corner, alternating between the two walls
## like notched logs do.
func _build_log_ends() -> void:
	# The top log keeps its ends inside: the roof overhang sits lower than it out there.
	for y in range(FOUNDATION, eave - LOG):
		var along_x := ((y - FOUNDATION) / LOG) % 2 == 0
		for corner_x in [-half.x, half.x - WALL]:
			for corner_z in [-half.y, half.y - WALL]:
				var low := Vector3i(corner_x, y, corner_z)
				var reach := Vector3i(LOG_END, 0, 0) if along_x else Vector3i(0, 0, LOG_END)
				var outward := Vector3i(signi(corner_x), 0, signi(corner_z)) * reach
				var start := low + outward.min(Vector3i.ZERO)
				var end := low + Vector3i(WALL - 1, 0, WALL - 1) + outward.max(Vector3i.ZERO)
				var id := ids[&"log_end"] if not _is_groove(y) else ids[&"log_dark"]
				_fill_empty(start, end, id)


func _build_openings() -> void:
	_build_door()
	_window_in_front(16)
	_window_in_back(0)
	_window_on_side(-half.x, 0)
	_window_on_side(half.x - 1, 0)


## A dark doorway two voxels deep, framed by pale posts that stand one voxel proud.
func _build_door() -> void:
	var front := half.y - 1
	var left := door_center - door_size.x / 2
	var right := door_center + door_size.x / 2 - 1
	var top := FOUNDATION + door_size.y - 1
	_cut(Vector3i(left, FOUNDATION, front - 1), Vector3i(door_size.x, door_size.y, 2))
	_fill(Vector3i(left, FOUNDATION, front - 2), Vector3i(right, top, front - 2), ids[&"door_dark"])
	for x in [left - 1, right + 1]:
		_fill(Vector3i(x, FOUNDATION, front), Vector3i(x, top, front + 1), ids[&"log_end"])


func _window_in_front(center: int) -> void:
	var low := Vector3i(center - WINDOW_SIZE.x / 2, FOUNDATION + WINDOW_BOTTOM, half.y - 1)
	_window(low, Vector3i(1, 0, 0), Vector3i(0, 0, -1))


func _window_in_back(center: int) -> void:
	var low := Vector3i(center - WINDOW_SIZE.x / 2, FOUNDATION + WINDOW_BOTTOM, -half.y)
	_window(low, Vector3i(1, 0, 0), Vector3i(0, 0, 1))


func _window_on_side(x: int, center: int) -> void:
	var low := Vector3i(x, FOUNDATION + WINDOW_BOTTOM, center - WINDOW_SIZE.x / 2)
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
	_window_sill(low, along, -inward)


## A pale sill under the window, one voxel wider on each side and standing out of the wall.
func _window_sill(low: Vector3i, along: Vector3i, outward: Vector3i) -> void:
	for step in range(-1, WINDOW_SIZE.x + 1):
		var under := low + along * step + Vector3i.DOWN
		grid.set_voxel(under, ids[&"log_end"])
		grid.set_voxel(under + outward, ids[&"log_end"])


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
