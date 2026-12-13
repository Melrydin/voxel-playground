class_name SpatialHash
extends RefCounted
## Agent indices bucketed by square cell, so a neighbour query only reads the cells the
## radius touches.

## How many agents the last near() compared against its radius.
var last_query_checks := 0
var _cell_metres: float
var _cells: Dictionary[Vector2i, PackedInt32Array] = {}
var _positions := PackedVector2Array()


func _init(cell_metres: float) -> void:
	_cell_metres = cell_metres


func rebuild(positions: PackedVector2Array) -> void:
	_positions = positions
	_cells.clear()
	for index in positions.size():
		var cell := _cell_of(positions[index])
		if not _cells.has(cell):
			_cells[cell] = PackedInt32Array()
		_cells[cell].append(index)


## Indices within radius of point; with a limit above 0 it stops after that many.
func near(point: Vector2, radius: float, limit: int = 0) -> PackedInt32Array:
	var found := PackedInt32Array()
	last_query_checks = 0
	var low := _cell_of(point - Vector2(radius, radius))
	var high := _cell_of(point + Vector2(radius, radius))
	var radius_squared := radius * radius
	for cell_z in range(low.y, high.y + 1):
		for cell_x in range(low.x, high.x + 1):
			var members: PackedInt32Array = _cells.get(Vector2i(cell_x, cell_z), PackedInt32Array())
			for index in members:
				if limit > 0 and found.size() >= limit:
					return found
				last_query_checks += 1
				if _positions[index].distance_squared_to(point) <= radius_squared:
					found.append(index)
	return found


func _cell_of(point: Vector2) -> Vector2i:
	return Vector2i(floori(point.x / _cell_metres), floori(point.y / _cell_metres))
