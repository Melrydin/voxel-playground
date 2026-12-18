extends GutTest


func _state(rain: float) -> WeatherState:
	var state := WeatherState.new()
	state.rain = rain
	return state


func test_blend_reaches_target_after_duration() -> void:
	var mix := WeatherMix.new()
	mix.set_target(_state(1.0), 4.0)
	mix.advance(1.0)
	assert_eq(mix.current().rain, 0.25)
	mix.advance(3.0)
	assert_eq(mix.current().rain, 1.0)


func test_retarget_starts_from_current_values() -> void:
	var mix := WeatherMix.new()
	mix.set_target(_state(1.0), 4.0)
	mix.advance(2.0)
	mix.set_target(_state(0.0), 2.0)
	assert_eq(mix.current().rain, 0.5)
	mix.advance(1.0)
	assert_eq(mix.current().rain, 0.25)


func test_wetness_rises_fast_and_dries_slow() -> void:
	var mix := WeatherMix.new()
	mix.set_target(_state(1.0), 0.0)
	mix.advance(30.0)
	assert_eq(mix.current().wetness, 1.0)
	mix.set_target(_state(0.0), 0.0)
	mix.advance(30.0)
	assert_almost_eq(mix.current().wetness, 5.0 / 6.0, 0.0001)
	mix.advance(150.0)
	assert_eq(mix.current().wetness, 0.0)


func test_clear_is_all_zero_except_defaults() -> void:
	var mix := WeatherMix.new()
	mix.set_target(load("res://demo/world/weather/states/clear.tres"), 0.0)
	assert_eq(
		mix.current(),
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


func test_advance_requests_updates_only_while_blending_or_wetness_changes() -> void:
	var mix := WeatherMix.new()
	assert_false(mix.advance(1.0))
	mix.set_target(_state(1.0), 2.0)
	assert_true(mix.advance(2.0))
	assert_true(mix.advance(30.0))
	assert_false(mix.advance(1.0))
	mix.set_target(_state(0.0), 0.0)
	assert_true(mix.advance(180.0))
	assert_false(mix.advance(1.0))
