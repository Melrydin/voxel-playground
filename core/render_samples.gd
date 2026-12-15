class_name RenderSamples
extends RefCounted

var _cpu := PackedFloat64Array()
var _gpu := PackedFloat64Array()


func add_render(cpu_ms: float, gpu_ms: float) -> void:
	if is_finite(cpu_ms) and cpu_ms > 0.0:
		_cpu.append(cpu_ms)
	if is_finite(gpu_ms) and gpu_ms > 0.0:
		_gpu.append(gpu_ms)


func summary() -> Dictionary:
	return {
		"cpu_count": _cpu.size(),
		"gpu_count": _gpu.size(),
		"cpu_ms": distribution(_cpu),
		"gpu_ms": distribution(_gpu),
	}


static func percentile_ms(values: PackedFloat64Array, fraction: float) -> float:
	if values.is_empty():
		return -1.0
	var sorted := values.duplicate()
	sorted.sort()
	return _rank(sorted, fraction)


static func distribution(values: PackedFloat64Array) -> Variant:
	if values.is_empty():
		return null
	var sorted := values.duplicate()
	sorted.sort()
	return {"p50": _rank(sorted, 0.5), "p95": _rank(sorted, 0.95), "p99": _rank(sorted, 0.99)}


static func _rank(sorted: PackedFloat64Array, fraction: float) -> float:
	return sorted[clampi(ceili(sorted.size() * fraction) - 1, 0, sorted.size() - 1)]
