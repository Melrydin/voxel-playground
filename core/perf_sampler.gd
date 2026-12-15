class_name PerfSampler
extends RefCounted
## Collects frame times and render counters of a measuring run and sums them up. The 1 % low
## (average FPS of the slowest 1 % of frames) shows hitches that the average swallows.

var _frame_ms := PackedFloat64Array()
var _draw_calls := 0
var _objects := 0
var _primitives := 0


func add_frame(delta: float, draw_calls: int, objects: int, primitives: int) -> void:
	_frame_ms.append(delta * 1000.0)
	_draw_calls += draw_calls
	_objects += objects
	_primitives += primitives


func summary() -> Dictionary:
	var frames := _frame_ms.size()
	var result := {
		"frames": frames,
		"frame_ms": RenderSamples.distribution(_frame_ms),
		"avg_fps": 0.0,
		"min_fps": 0.0,
		"low_1_percent_fps": 0.0,
		"avg_draw_calls": 0.0,
		"avg_objects": 0.0,
		"avg_primitives": 0.0,
	}
	if frames == 0:
		return result
	var sorted := _frame_ms.duplicate()
	sorted.sort()
	result.avg_fps = frames * 1000.0 / _sum(sorted)
	result.min_fps = 1000.0 / maxf(sorted[frames - 1], 0.1)
	var slowest := maxi(1, frames / 100)
	result.low_1_percent_fps = slowest * 1000.0 / _sum(sorted.slice(frames - slowest))
	result.avg_draw_calls = float(_draw_calls) / frames
	result.avg_objects = float(_objects) / frames
	result.avg_primitives = float(_primitives) / frames
	return result


static func format(summary: Dictionary) -> String:
	return (
		"avg %.1f fps · min %.1f · 1%% %.1f · %d draws · %d objects · %.1f M prims"
		% [
			summary.avg_fps,
			summary.min_fps,
			summary.low_1_percent_fps,
			roundi(summary.avg_draw_calls),
			roundi(summary.avg_objects),
			summary.avg_primitives / 1_000_000.0,
		]
	)


static func _sum(values: PackedFloat64Array) -> float:
	var total := 0.0
	for value in values:
		total += value
	return maxf(total, 0.1)
