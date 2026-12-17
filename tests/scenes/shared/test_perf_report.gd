extends GutTest

const ENDPOINT := {
	"vram": 2097152,
	"static": 1048576,
	"sim": 0.25,
	"views": 0.5,
	"records": [],
	"counts": {},
	"face_counts": {},
}


func test_line_reads_memory_and_agent_times_from_the_endpoint() -> void:
	var summary := {
		"avg_fps": 60.0,
		"min_fps": 50.0,
		"low_1_percent_fps": 55.0,
		"avg_draw_calls": 10.0,
		"avg_objects": 20.0,
		"avg_primitives": 1000000.0,
	}
	var text := PerfReport.line("cabin", summary, ENDPOINT)
	assert_true(text.begins_with("cabin | "), text)
	assert_string_contains(text, "vram 2 MB | static 1 MB | sim 0.25 ms | views 0.50 ms")


## The director keeps ticking during a ride's reload.
func test_reports_use_endpoint_agent_values() -> void:
	var director := AgentDirector.new()
	director._step_ms = 0.25
	director._view_sync_ms = 0.5
	var endpoint := PerfEndpoint.capture(null, director)
	director._step_ms = 1.0
	director._view_sync_ms = 2.0
	var text := PerfReport.line("cabin", PerfSampler.new().summary(), endpoint)
	assert_string_contains(text, "sim 0.25 ms | views 0.50 ms")
	var metrics := PerfReport.agent_metrics(director, endpoint)
	assert_eq(metrics.smoothed_tick_ms, {"simulation": 0.25, "views": 0.5})
	assert_eq(metrics.sheep, director.sheep_count)
	director.free()
	assert_eq(PerfReport.agent_metrics(null, ENDPOINT), {})


func test_finish_marks_a_static_world_without_region_stats() -> void:
	var report := {"avg_draw_calls": 10, "avg_primitives": 99}
	PerfReport.finish(report, ENDPOINT, -1)
	assert_eq(report.draws, 10)
	assert_eq(report.vram, 2097152)
	assert_null(report.first_visible_ms)
	assert_null(report.region_stats)
	assert_false(report.has("face_cull"))


func test_finish_adds_streaming_counts_and_face_cull() -> void:
	var report := {"avg_draw_calls": 1, "avg_primitives": 2}
	var endpoint := ENDPOINT.duplicate()
	endpoint.counts = {"loaded_regions": 7}
	var no_records: Array[Dictionary] = []
	endpoint.records = no_records
	endpoint.face_counts = {
		"mode": &"count", "regions": 4, "rects": 100, "culled": 20, "extra_draws": 8
	}
	PerfReport.finish(report, endpoint, 1200)
	assert_eq(report.first_visible_ms, 1200)
	assert_eq(report.region_stats.loaded_regions, 7)
	assert_eq(report.get("face_cull"), endpoint.face_counts)
	var text := PerfReport.line("cabin", PerfSampler.new().summary(), endpoint)
	assert_string_contains(text, "face cull 20/100 rects across 4 regions, 8 extra draws")


## The padding a run really used must be in the metadata: a stale native library falls back to the script one.
func test_run_metadata_names_the_effective_padding() -> void:
	var camera := OrbitCamera.new()
	var params := OverworldParams.new()
	for requested in [true, false]:
		params.native_padding = requested
		var metadata := PerfReport.run_metadata({}, params, Vector2i(64, 48), null, camera, {})
		assert_eq(metadata.padding, String(VoxelMesher.effective_padding(requested)))
	params.native_padding = false
	assert_eq(
		PerfReport.run_metadata({}, params, Vector2i(64, 48), null, camera, {}).padding, "script"
	)
	camera.free()
