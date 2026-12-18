class_name WeatherMix
extends RefCounted

const WETTING_SECONDS := 30.0
const DRYING_SECONDS := 180.0

var _values := WeatherState.new().get_values()
var _source := _values.duplicate()
var _target := _values.duplicate()
var _duration := 0.0
var _remaining := 0.0
var _wetness := 0.0


func set_target(state: WeatherState, seconds: float) -> void:
	_source = _values.duplicate()
	_target = state.get_values()
	_duration = maxf(0.0, seconds)
	_remaining = _duration
	if _duration == 0.0:
		_values = _target.duplicate()


func advance(delta: float) -> bool:
	var previous_wetness := _wetness
	delta = maxf(0.0, delta)
	var blend_step := minf(delta, _remaining)
	if blend_step > 0.0:
		var old_rain: float = _values.rain
		_remaining -= blend_step
		var share := 1.0 - _remaining / _duration
		for field: String in _target:
			_values[field] = lerpf(_source[field], _target[field], share)
		_apply_wetness(blend_step, (old_rain + _values.rain) * 0.5)
	_apply_wetness(delta - blend_step, _values.rain)
	return blend_step > 0.0 or previous_wetness != _wetness


func current() -> Dictionary:
	var values := _values.duplicate()
	values.wetness = _wetness
	return values


func _apply_wetness(delta: float, rain: float) -> void:
	var rate := rain / WETTING_SECONDS if rain > 0.0 else -1.0 / DRYING_SECONDS
	_wetness = clampf(_wetness + rate * delta, 0.0, 1.0)
