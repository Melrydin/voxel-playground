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
