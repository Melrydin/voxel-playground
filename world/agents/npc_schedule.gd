class_name NpcSchedule
extends Resource
## Where a villager is during the day: stops as Vector3(x, z, hour), sorted by hour. Near the
## camera the villager walks the stops in order; far away it simply is at the current one.

@export var stops: Array[Vector3] = []


## The stop of the latest hour not after `hour`; before the first stop, the last one, from the
## evening before.
func place_at(hour: float) -> Vector2:
	if stops.is_empty():
		return Vector2.ZERO
	var current := stops[stops.size() - 1]
	for stop in stops:
		if stop.z <= hour:
			current = stop
	return Vector2(current.x, current.y)


func stop_point(index: int) -> Vector2:
	var stop := stops[posmod(index, stops.size())]
	return Vector2(stop.x, stop.y)
