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
