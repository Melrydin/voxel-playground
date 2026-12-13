extends GutTest

const MIX_PATH := "res://world/weather/weather_mix.gd"
const STATE_PATH := "res://world/weather/weather_state.gd"


func _mix() -> RefCounted:
	assert_true(ResourceLoader.exists(MIX_PATH), "weather mix is available")
	return load(MIX_PATH).new() if ResourceLoader.exists(MIX_PATH) else null


func _state(rain: float) -> Resource:
	var state: Resource = load(STATE_PATH).new()
	state.set("rain", rain)
	return state


func test_blend_reaches_target_after_duration() -> void:
	var mix := _mix()
	if mix == null:
		return
	mix.call("set_target", _state(1.0), 4.0)
	mix.call("advance", 1.0)
	assert_eq(mix.call("current").rain, 0.25)
	mix.call("advance", 3.0)
	assert_eq(mix.call("current").rain, 1.0)


func test_retarget_starts_from_current_values() -> void:
	var mix := _mix()
	if mix == null:
		return
	mix.call("set_target", _state(1.0), 4.0)
	mix.call("advance", 2.0)
	mix.call("set_target", _state(0.0), 2.0)
	assert_eq(mix.call("current").rain, 0.5)
	mix.call("advance", 1.0)
	assert_eq(mix.call("current").rain, 0.25)


func test_wetness_rises_fast_and_dries_slow() -> void:
	var mix := _mix()
	if mix == null:
		return
	mix.call("set_target", _state(1.0), 0.0)
	mix.call("advance", 30.0)
	assert_eq(mix.call("current").wetness, 1.0)
	mix.call("set_target", _state(0.0), 0.0)
	mix.call("advance", 30.0)
	assert_almost_eq(mix.call("current").wetness, 5.0 / 6.0, 0.0001)
	mix.call("advance", 150.0)
	assert_eq(mix.call("current").wetness, 0.0)


func test_clear_is_all_zero_except_defaults() -> void:
	var mix := _mix()
	if mix == null:
		return
	mix.call("set_target", load("res://world/weather/states/clear.tres"), 0.0)
	assert_eq(
		mix.call("current"),
		{
			"rain": 0.0,
			"snow": 0.0,
			"wind": 0.5,
			"cloud_cover": 0.0,
			"fog_density": 0.0,
			"lightning": 0.0,
			"wetness": 0.0
		}
	)
