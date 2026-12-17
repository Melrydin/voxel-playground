extends GutTest
## PerfRun with synthetic frames: it must end every run in exactly one report, and a ride's reload
## clock must start at the end pose, before the endpoint snapshot is asked for.

const ENDPOINT := {
	"vram": 1048576,
	"static": 1048576,
	"sim": 0.0,
	"views": 0.0,
	"records": [],
	"counts": {},
	"face_counts": {},
}

var _camera: OrbitCamera


func before_each() -> void:
	_camera = autofree(OrbitCamera.new())


func _frame(now_msec := 0, view_complete := true) -> Dictionary:
	return {
		"camera": _camera,
		"now_msec": now_msec,
		"view_complete": view_complete,
		"draw_calls": 10,
		"objects": 20,
		"primitives": 1000,
		"render_cpu": 1.0,
		"render_gpu": 2.0,
		"pending_visible": 0,
	}


func _ride_run(options := {"fps-report": "1"}) -> PerfRun:
	return PerfRun.new(options, 1.0, RouteRide.create(options.merged({"route": "stream"}), 100.0))


func _context() -> Dictionary:
	return {
		"params": OverworldParams.new(),
		"viewport_size": Vector2i(64, 64),
		"weather_name": null,
		"camera": _camera,
		"director": null,
	}


func test_static_run_waits_for_warmup_then_the_report_length() -> void:
	var run := PerfRun.new({"fps-report": "1"}, 1.0)
	assert_eq(run.step(2.0, _frame()), PerfRun.Status.CONTINUE)
	assert_eq(run.step(1.5, _frame()), PerfRun.Status.CONTINUE)
	assert_eq(run.step(1.0, _frame()), PerfRun.Status.ENDPOINT)
	assert_eq(run.finish(ENDPOINT, 0, 0), PerfRun.Status.DONE)


func test_static_run_ignores_frames_until_the_view_is_complete() -> void:
	var run := PerfRun.new({"fps-report": "1"}, 1.0)
	assert_eq(run.step(100.0, _frame(0, false)), PerfRun.Status.CONTINUE)
	assert_eq(run.step(100.0, _frame()), PerfRun.Status.ENDPOINT)


func test_ride_with_complete_endpoint_reports_zero_reload() -> void:
	var run := _ride_run()
	assert_eq(run.step(100.0, _frame(500)), PerfRun.Status.ENDPOINT)
	assert_true(run.is_reloading(), "the clock starts before the snapshot")
	assert_eq(run.finish(ENDPOINT, 0, 500), PerfRun.Status.DONE)
	assert_string_contains(run.reports({}).text, "reload 0 ms")


func test_ride_polls_the_reload_over_three_ticks() -> void:
	var run := _ride_run()
	run.step(100.0, _frame(1000))
	assert_eq(run.finish(ENDPOINT, 4, 1000), PerfRun.Status.CONTINUE)
	var second := _frame(1016)
	second.pending_visible = 2
	assert_eq(run.step(0.016, second), PerfRun.Status.CONTINUE)
	assert_eq(run.step(0.016, _frame(1033)), PerfRun.Status.DONE)
	assert_string_contains(run.reports({}).text, "reload 33 ms")


func test_text_and_json_report_agree_on_the_run() -> void:
	var run := _ride_run({"fps-report": "1", "perf-detail": "", "spot": "cabin"})
	run.step(100.0, _frame(0))
	run.finish(ENDPOINT, 0, 0)
	var reports := run.reports(_context())
	var json: Dictionary = JSON.parse_string(reports.json)
	assert_string_contains(reports.text, "cabin | ")
	assert_eq(json.spot, "cabin")
	assert_eq(json.reload_ms, 0)
	assert_eq(json.route, "stream")
	assert_eq(json.avg_draw_calls, 10.0)


func test_missing_optional_fields_leave_text_only() -> void:
	var run := PerfRun.new({"fps-report": "1"}, 1.0)
	run.step(100.0, _frame())
	run.finish(ENDPOINT, 0, 0)
	var reports := run.reports({})
	assert_eq(reports.json, "")
	assert_true(String(reports.text).begins_with("default | "), reports.text)
	assert_false(String(reports.text).contains("reload"))
