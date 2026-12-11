@tool
class_name CabinProps
extends RefCounted
## The cabin's stone and furniture: the plinth under the logs and the stairs to the door.
## Static builders that paint into the cabin's grid; positions follow CabinRecipe's layout.

const STONE_BLOCK := Vector2i(3, 2)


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
