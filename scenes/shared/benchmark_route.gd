class_name BenchmarkRoute
extends RefCounted
## A repeatable camera ride for --route=stream: cabin, river, edge and back, at fixed seconds.
## Stops are relative to the map's size, so a larger map is crossed at the same relative places.
## `stream` keeps the 30 s timing on every map, so a large map is a stress test; `bounded` takes
## the same stops but stretches each leg so the focus never moves faster than BOUNDED_SPEED.

const STREAM := &"stream"
const BOUNDED := &"bounded"
const BOUNDED_SPEED := 10.0
const DURATION := 30.0
const TIMES: Array[float] = [0.0, 8.0, 16.0, 30.0]
const FOCUS: Array[Vector2] = [
	Vector2(0.50, 0.50), Vector2(0.22, 0.45), Vector2(0.78, 0.78), Vector2(0.50, 0.50)
]
const DISTANCES: Array[float] = [36.0, 18.0, 50.0, 36.0]
const YAWS: Array[float] = [0.0, 20.0, 180.0, 360.0]
const PITCHES: Array[float] = [-60.0, -60.0, -50.0, -60.0]


static func is_valid_route(route: StringName) -> bool:
	return route == STREAM or route == BOUNDED


static func focus_at(seconds: float, size_m: float, times: Array[float] = TIMES) -> Vector2:
	return _blend(FOCUS, seconds, times) * size_m


static func distance_at(seconds: float, times: Array[float] = TIMES) -> float:
	return _blend(DISTANCES, seconds, times)


static func yaw_at(seconds: float, times: Array[float] = TIMES) -> float:
	return _blend(YAWS, seconds, times)


static func pitch_at(seconds: float, times: Array[float] = TIMES) -> float:
	return _blend(PITCHES, seconds, times)


## Stop times with every leg at least as long as its length needs at `max_speed` metres per second.
static func times_for(size_m: float, max_speed: float) -> Array[float]:
	var times: Array[float] = [TIMES[0]]
	for index in range(1, TIMES.size()):
		var metres := (FOCUS[index] - FOCUS[index - 1]).length() * size_m
		var leg := maxf(TIMES[index] - TIMES[index - 1], metres / max_speed)
		times.append(times[-1] + leg)
	return times


static func duration_for(size_m: float, max_speed: float) -> float:
	return times_for(size_m, max_speed)[-1]


## Whether the 30 s ride crosses some leg faster than the bounded speed on a map of `size_m`.
static func is_stress(size_m: float) -> bool:
	return duration_for(size_m, BOUNDED_SPEED) > DURATION + 0.001


## Seconds on the ride from a command-line value, or -1.0 when it is not a number in 0..duration.
static func parse_time(value: String, duration: float) -> float:
	if not value.is_valid_float():
		return -1.0
	var seconds := value.to_float()
	return seconds if seconds >= 0.0 and seconds <= duration else -1.0


## Linear between the two stops around `seconds`; before the first or after the last stop, that stop.
static func _blend(values: Array, seconds: float, times: Array[float]) -> Variant:
	var clamped := clampf(seconds, times[0], times[-1])
	for index in range(1, times.size()):
		if clamped <= times[index]:
			var span := times[index] - times[index - 1]
			return lerp(values[index - 1], values[index], (clamped - times[index - 1]) / span)
	return values[-1]
