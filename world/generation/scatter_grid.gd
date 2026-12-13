@tool
class_name ScatterGrid
extends RefCounted
## A jittered grid of candidate spots: each cell holds one spot and a priority, both decided by
## the cell alone. Uses the salts salt, salt + 1 and salt + 2.

var world_seed: int
var salt: int
var cell_size: int
var jitter: int


func _init(seed_value: int, salt_value: int, size: int, jitter_voxels: int) -> void:
	world_seed = seed_value
	salt = salt_value
	cell_size = size
	jitter = jitter_voxels


func spot(cell: Vector2i) -> Vector2i:
	var centre := cell * cell_size + Vector2i(cell_size / 2, cell_size / 2)
	return (
		centre
		+ Vector2i(
			WorldHash.range_int(world_seed, cell.x, cell.y, salt, -jitter, jitter),
			WorldHash.range_int(world_seed, cell.x, cell.y, salt + 1, -jitter, jitter)
		)
	)


func priority(cell: Vector2i) -> int:
	return WorldHash.hash_int(world_seed, cell.x, cell.y, salt + 2)


## The cells whose spot lies inside area.
func cells_in(area: Rect2i) -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	if not area.has_area():
		return cells
	var reach := cell_size / 2 + jitter
	var low := Vector2i(
		floori(float(area.position.x - reach) / cell_size),
		floori(float(area.position.y - reach) / cell_size)
	)
	var high := Vector2i(
		floori(float(area.end.x + reach) / cell_size), floori(float(area.end.y + reach) / cell_size)
	)
	for z in range(low.y, high.y + 1):
		for x in range(low.x, high.x + 1):
			if area.has_point(spot(Vector2i(x, z))):
				cells.append(Vector2i(x, z))
	return cells
