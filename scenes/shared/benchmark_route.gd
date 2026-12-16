class_name BenchmarkRoute
extends RefCounted
## A repeatable camera ride for --route=stream: cabin, river, edge and back, at fixed seconds.
## Stops are relative to the map's size, so a larger map is crossed at the same relative places.

const STREAM := &"stream"
const DURATION := 30.0
const TIMES: Array[float] = [0.0, 8.0, 16.0, 30.0]
const FOCUS: Array[Vector2] = [
	Vector2(0.50, 0.50), Vector2(0.22, 0.45), Vector2(0.78, 0.78), Vector2(0.50, 0.50)
]
const DISTANCES: Array[float] = [36.0, 18.0, 50.0, 36.0]
const YAWS: Array[float] = [0.0, 20.0, 180.0, 360.0]
const PITCHES: Array[float] = [-60.0, -60.0, -50.0, -60.0]


static func is_valid_route(route: StringName) -> bool:
	return route == STREAM


static func focus_at(seconds: float, size_m: float) -> Vector2:
	return _blend(FOCUS, seconds) * size_m


static func distance_at(seconds: float) -> float:
	return _blend(DISTANCES, seconds)


static func yaw_at(seconds: float) -> float:
	return _blend(YAWS, seconds)


static func pitch_at(seconds: float) -> float:
	return _blend(PITCHES, seconds)


## Linear between the two stops around `seconds`; before the first or after the last stop, that stop.
static func _blend(values: Array, seconds: float) -> Variant:
	var clamped := clampf(seconds, TIMES[0], TIMES[-1])
	for index in range(1, TIMES.size()):
		if clamped <= TIMES[index]:
			var span := TIMES[index] - TIMES[index - 1]
			return lerp(values[index - 1], values[index], (clamped - TIMES[index - 1]) / span)
	return values[-1]
