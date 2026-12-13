class_name NpcWalker
extends RefCounted
## One villager's way along an A* path over the walk map. Without a path it waits and asks
## for a retry after RETRY_SECONDS instead of walking straight or blocking the frame.

const RETRY_SECONDS := 2.0

var waiting := false
## The schedule stop the villager walks to.
var stop_index := 0
var position := Vector2.ZERO
var _path := PackedVector2Array()
var _next := 0
var _retry_timer := 0.0


## Plans from `from` to `to`; false, and waiting, when no way exists.
func plan(astar: AStarGrid2D, walk: WalkMap, from: Vector2, to: Vector2) -> bool:
	position = from
	_next = 0
	var start := walk.cell_of(from)
	var goal := walk.cell_of(to)
	var region := astar.region
	if not region.has_point(start) or not region.has_point(goal) or astar.is_point_solid(goal):
		_path = PackedVector2Array()
	else:
		_path = astar.get_point_path(start, goal)
	waiting = _path.is_empty()
	_retry_timer = 0.0
	return not waiting


## Walks `distance` metres along the path and returns where that ends.
func advance(distance: float) -> Vector2:
	var left := distance
	while left > 0.0 and _next < _path.size():
		var target := _path[_next]
		var step := position.distance_to(target)
		if step <= left:
			position = target
			left -= step
			_next += 1
		else:
			position = position.move_toward(target, left)
			left = 0.0
	return position


## Puts the villager at point without a path, so it counts as arrived there.
func stand_at(point: Vector2) -> void:
	position = point
	_path = PackedVector2Array()
	_next = 0
	waiting = false


func arrived() -> bool:
	return not waiting and _next >= _path.size()


## Counts the wait; true once every RETRY_SECONDS.
func retry_due(delta: float) -> bool:
	_retry_timer += delta
	if _retry_timer < RETRY_SECONDS:
		return false
	_retry_timer = 0.0
	return true
