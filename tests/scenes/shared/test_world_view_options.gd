extends GutTest
## `--fps-report` without a value must not turn into float("") = 0 s, which would quit at once.

const WorldView := preload("res://scenes/shared/world_view.gd")


func test_empty_report_value_defaults_to_eight_seconds() -> void:
	assert_eq(WorldView.report_seconds({"fps-report": ""}), 8.0)


func test_report_value_is_read() -> void:
	assert_eq(WorldView.report_seconds({"fps-report": "3"}), 3.0)


func test_spot_defaults_to_default() -> void:
	assert_eq(WorldView.spot_name({}), "default")
	assert_eq(WorldView.spot_name({"spot": "river"}), "river")


## The crowd benchmark spot relies on --agents; a typo must fall back, not spawn zero agents.
func test_agent_counts_from_options() -> void:
	assert_eq(WorldView.agent_counts({"agents": "500,1000"}, Vector2i(12, 2)), Vector2i(500, 1000))
	assert_eq(WorldView.agent_counts({}, Vector2i(12, 2)), Vector2i(12, 2))
	assert_eq(WorldView.agent_counts({"agents": "500"}, Vector2i(12, 2)), Vector2i(12, 2))
	assert_eq(WorldView.agent_counts({"agents": "a,b"}, Vector2i(12, 2)), Vector2i(12, 2))


## The night screenshot needs a fixed hour; without --time the lighting keeps its own.
func test_time_of_day_option() -> void:
	assert_eq(WorldView.time_of_day({"time": "23"}), 23.0)
	assert_eq(WorldView.time_of_day({"time": "x"}), -1.0)
	assert_eq(WorldView.time_of_day({}), -1.0)


## Season screenshots need a fixed season; without --season the clock keeps its own.
func test_season_option() -> void:
	assert_eq(WorldView.season_of({"season": "3.1"}), 3.1)
	assert_eq(WorldView.season_of({"season": "winter"}), -1.0)
	assert_eq(WorldView.season_of({}), -1.0)


## The measuring route starts and ends on the cabin, so runs begin and end on the same picture.
func test_perf_27_1() -> void:
	assert_eq(BenchmarkRoute.focus_at(0.0, 100.0), Vector2(50, 50))
	assert_eq(BenchmarkRoute.focus_at(30.0, 100.0), Vector2(50, 50))


## The river stop scales with the map, so a larger map is crossed at the same relative places.
func test_perf_27_2() -> void:
	assert_eq(BenchmarkRoute.focus_at(8.0, 1000.0), Vector2(220, 450))


func test_perf_27_3() -> void:
	assert_eq(BenchmarkRoute.distance_at(16.0), 50.0)


func test_route_interpolates_linearly_between_stops() -> void:
	assert_eq(BenchmarkRoute.focus_at(4.0, 100.0), Vector2(36, 47.5))
	assert_eq(BenchmarkRoute.distance_at(4.0), 27.0)
	assert_eq(BenchmarkRoute.yaw_at(23.0), 270.0, "halfway from 180 to 360 degrees")
	assert_eq(BenchmarkRoute.pitch_at(0.0), -60.0)
	assert_eq(BenchmarkRoute.pitch_at(16.0), -50.0)


func test_route_clamps_outside_its_duration() -> void:
	assert_eq(BenchmarkRoute.focus_at(-5.0, 100.0), Vector2(50, 50))
	assert_eq(BenchmarkRoute.focus_at(99.0, 100.0), Vector2(50, 50))
	assert_eq(BenchmarkRoute.DURATION, 30.0)


func test_route_option_rejects_unknown_routes() -> void:
	assert_true(BenchmarkRoute.is_valid_route(&"stream"))
	assert_false(BenchmarkRoute.is_valid_route(&"static"))


func test_route_option_accepts_bounded() -> void:
	assert_true(BenchmarkRoute.is_valid_route(&"bounded"))


## On the reference map no stop is crossed faster than the cap, so the bounded ride is the 30 s ride.
func test_bounded_times_equal_stream_times_on_the_reference_map() -> void:
	assert_eq(BenchmarkRoute.times_for(100.0, BenchmarkRoute.BOUNDED_SPEED), BenchmarkRoute.TIMES)
	assert_eq(BenchmarkRoute.duration_for(100.0, BenchmarkRoute.BOUNDED_SPEED), 30.0)


## A stop 284 m away at 10 m/s takes 28.4 s instead of 8 s; the focus never moves faster than 10 m/s.
func test_bounded_times_stretch_fast_segments_on_a_large_map() -> void:
	var times := BenchmarkRoute.times_for(1000.0, BenchmarkRoute.BOUNDED_SPEED)
	assert_almost_eq(times[1], 28.4, 0.1)
	var step := 0.5
	var previous := BenchmarkRoute.focus_at(0.0, 1000.0, times)
	for index in range(1, int(times[-1] / step) + 1):
		var focus := BenchmarkRoute.focus_at(index * step, 1000.0, times)
		assert_lte(focus.distance_to(previous) / step, BenchmarkRoute.BOUNDED_SPEED + 0.01)
		previous = focus
	assert_eq(BenchmarkRoute.focus_at(times[-1], 1000.0, times), Vector2(500, 500))


func test_bounded_ride_keeps_the_stops_of_the_stream_route() -> void:
	var times := BenchmarkRoute.times_for(1000.0, BenchmarkRoute.BOUNDED_SPEED)
	assert_eq(BenchmarkRoute.focus_at(times[1], 1000.0, times), Vector2(220, 450))
	assert_eq(BenchmarkRoute.distance_at(times[2], times), 50.0)
	assert_eq(BenchmarkRoute.yaw_at(times[3], times), 360.0)


func test_stream_route_is_a_stress_test_when_scaled_beyond_the_cap() -> void:
	assert_false(BenchmarkRoute.is_stress(100.0))
	assert_true(BenchmarkRoute.is_stress(1000.0))


func test_route_time_parses_seconds_within_the_ride() -> void:
	assert_eq(BenchmarkRoute.parse_time("8", 30.0), 8.0)
	assert_eq(BenchmarkRoute.parse_time("0", 30.0), 0.0)
	assert_eq(BenchmarkRoute.parse_time("30", 30.0), 30.0)


func test_route_time_rejects_bad_values() -> void:
	assert_eq(BenchmarkRoute.parse_time("", 30.0), -1.0)
	assert_eq(BenchmarkRoute.parse_time("soon", 30.0), -1.0)
	assert_eq(BenchmarkRoute.parse_time("-2", 30.0), -1.0)
	assert_eq(BenchmarkRoute.parse_time("31", 30.0), -1.0)


## Both rides stop at their schedule, so --fps-report=8 or 60 never ends a ride at the wrong stop.
func test_ride_samples_for_its_schedule_whatever_fps_report_asks() -> void:
	var stream := RouteRide.create({"route": "stream"}, 100.0)
	var bounded := RouteRide.create({"route": "bounded"}, 1000.0)
	assert_eq(RouteRide.measure_seconds(stream, 8.0), 30.0)
	assert_eq(RouteRide.measure_seconds(stream, 60.0), 30.0)
	assert_almost_eq(
		RouteRide.measure_seconds(bounded, 8.0), BenchmarkRoute.duration_for(1000.0, 10.0), 0.001
	)
	assert_eq(RouteRide.measure_seconds(null, 8.0), 8.0, "static runs keep --fps-report")
	assert_eq(RouteRide.measure_seconds(null, 60.0), 60.0)


func test_reload_of_an_already_complete_endpoint_reports_zero() -> void:
	var ride := RouteRide.create({"route": "stream"}, 100.0)
	ride.begin_reload(5000)
	assert_true(ride.poll_reload(0, 5000))
	assert_eq(ride.reload_ms, 0)


func test_reload_measures_from_the_stop_until_nothing_is_pending() -> void:
	var ride := RouteRide.create({"route": "stream"}, 100.0)
	ride.begin_reload(5000)
	assert_false(ride.poll_reload(4, 5100))
	assert_false(ride.poll_reload(1, 5200))
	assert_true(ride.poll_reload(0, 5350))
	assert_eq(ride.reload_ms, 350)


func test_reload_gives_up_after_the_timeout() -> void:
	var ride := RouteRide.create({"route": "stream"}, 100.0)
	ride.begin_reload(0)
	assert_false(ride.poll_reload(2, 29999))
	assert_true(ride.poll_reload(2, 30000))
	assert_eq(ride.reload_ms, -1)


func test_route_metadata_exists_only_for_an_accepted_ride() -> void:
	assert_eq(RouteRide.metadata(null), {"route": "static"})
	var rejected := RouteRide.create({"route": "foo"}, 100.0)
	assert_null(rejected)
	assert_eq(RouteRide.metadata(rejected), {"route": "static"})
	var ride := RouteRide.create({"route": "bounded"}, 100.0)
	assert_eq(RouteRide.metadata(ride).route, &"bounded")
	assert_true(RouteRide.metadata(ride).has("route_stress"))


func test_route_time_without_a_valid_route_makes_no_ride() -> void:
	assert_null(RouteRide.create({"route-time": "8", "screenshot": "a.png"}, 100.0))
