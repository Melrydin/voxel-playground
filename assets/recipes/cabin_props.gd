@tool
class_name CabinProps
extends RefCounted
## The cabin's stone and furniture: the plinth under the logs, the stairs to the door, a
## lantern, a bench and a woodpile.
## Static builders that paint into the cabin's grid; positions follow CabinRecipe's layout.

const STONE_BLOCK := Vector2i(3, 2)
## Low corner of the lantern box, right of the door, under the eave.
const LANTERN_AT := Vector3i(-2, 26, 27)
const LANTERN_SIZE := Vector3i(3, 8, 3)
const LANTERN_GLOW_OFFSET := Vector3i(1, 1, 2)
## Left leg of the bench in front of the front window; the seat is one voxel off the wall.
const BENCH_AT := Vector3i(8, 12, 29)
const BENCH_LENGTH := 16
const BENCH_DEPTH := 3
## Low corner of the woodpile in front of the right wall.
const WOODPILE_AT := Vector3i(26, 0, 32)
const WOODPILE_BASE := 6
const SPLIT_LENGTH := 6


## A plinth one voxel wider than the walls on every side, in blocks of light and dark stone.
static func build_foundation(
	grid: VoxelGrid, ids: Dictionary[StringName, int], rng: RandomNumberGenerator
) -> void:
	var half := CabinRecipe.HALF
	var low := Vector3i(-half.x - 1, 0, -half.y - 1)
	var high := Vector3i(half.x, CabinRecipe.FOUNDATION - 1, half.y)
	_fill_stone(grid, ids, rng, low, high)


## Two stone steps in front of the door; the world's footpath starts where they end.
static func build_stairs(
	grid: VoxelGrid, ids: Dictionary[StringName, int], rng: RandomNumberGenerator
) -> void:
	var half_door := CabinRecipe.DOOR_SIZE.x / 2
	var left := CabinRecipe.DOOR_CENTER - half_door - 2
	var right := CabinRecipe.DOOR_CENTER + half_door + 1
	var front := CabinRecipe.HALF.y
	var low_step := Vector3i(right, 1, front + CabinRecipe.STAIRS_DEPTH)
	_fill_stone(grid, ids, rng, Vector3i(left, 0, front), low_step)
	_fill_stone(grid, ids, rng, Vector3i(left, 2, front), Vector3i(right, 3, front + 3))


## Fills a box with stone, choosing light or dark per block so it reads as masonry.
static func _fill_stone(
	grid: VoxelGrid,
	ids: Dictionary[StringName, int],
	rng: RandomNumberGenerator,
	low: Vector3i,
	high: Vector3i
) -> void:
	var shades: Dictionary[Vector3i, int] = {}
	for z in range(low.z, high.z + 1):
		for y in range(low.y, high.y + 1):
			for x in range(low.x, high.x + 1):
				var block := Vector3i(floori((x + z) / float(STONE_BLOCK.x)), y / STONE_BLOCK.y, 0)
				if not shades.has(block):
					var dark := rng.randf() < 0.35
					shades[block] = (
						ids[&"foundation_stone_dark"] if dark else ids[&"foundation_stone"]
					)
				grid.set_voxel(Vector3i(x, y, z), shades[block])


## A dark box with a glowing strip on its front face.
static func build_lantern(grid: VoxelGrid, ids: Dictionary[StringName, int], at: Vector3i) -> void:
	grid.fill_box(at, at + LANTERN_SIZE - Vector3i.ONE, ids[&"window_frame"])
	var glow := at + LANTERN_GLOW_OFFSET
	grid.fill_box(glow, glow + Vector3i(0, LANTERN_SIZE.y - 3, 0), ids[&"lantern_glow"])


## A two-voxel seat on two legs; `at` is the top of the left leg, where the seat begins.
static func build_bench(
	grid: VoxelGrid, ids: Dictionary[StringName, int], at: Vector3i, length: int
) -> void:
	var wood := ids[&"log_end"]
	grid.fill_box(at, at + Vector3i(length - 1, 1, BENCH_DEPTH - 1), wood)
	for leg_x in [at.x, at.x + length - 1]:
		grid.fill_box(Vector3i(leg_x, 0, at.z), Vector3i(leg_x, at.y - 1, at.z + 1), wood)


## Split logs stacked in a pyramid, their pale cut ends facing out of the stack.
static func build_woodpile(
	grid: VoxelGrid, ids: Dictionary[StringName, int], rng: RandomNumberGenerator, at: Vector3i
) -> void:
	for row in WOODPILE_BASE:
		for index in WOODPILE_BASE - row:
			var low := at + Vector3i(index * 2 + row, row * 2, 0)
			var dark := rng.randf() < 0.3
			_build_split(grid, ids, low, ids[&"log_dark"] if dark else ids[&"firewood"])


static func _build_split(
	grid: VoxelGrid, ids: Dictionary[StringName, int], low: Vector3i, bark: int
) -> void:
	grid.fill_box(low, low + Vector3i(1, 1, SPLIT_LENGTH - 1), bark)
	for end_z in [low.z, low.z + SPLIT_LENGTH - 1]:
		grid.fill_box(
			Vector3i(low.x, low.y, end_z), Vector3i(low.x + 1, low.y + 1, end_z), ids[&"log_end"]
		)
