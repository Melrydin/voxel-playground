extends GutTest
## The fps report's arithmetic: averages hide single hitches, so min and the 1 % low must show
## them, and an empty run must still summarise instead of dividing by zero.


func test_empty_sampler_reports_zero_frames() -> void:
	var summary := PerfSampler.new().summary()
	assert_eq(summary.frames, 0)
	assert_eq(summary.avg_fps, 0.0)
	assert_eq(summary.min_fps, 0.0)


func test_average_and_min() -> void:
	var sampler := PerfSampler.new()
	for index in 99:
		sampler.add_frame(0.01, 0, 0, 0)
	sampler.add_frame(0.1, 0, 0, 0)
	var summary := sampler.summary()
	assert_almost_eq(summary.min_fps, 10.0, 0.01)
	assert_almost_eq(summary.avg_fps, 100.0 / 1.09, 0.01)


func test_one_percent_low_catches_single_hitch() -> void:
	var sampler := PerfSampler.new()
	for index in 199:
		sampler.add_frame(1.0 / 200.0, 0, 0, 0)
	sampler.add_frame(1.0 / 20.0, 0, 0, 0)
	assert_lt(sampler.summary().low_1_percent_fps, 40.0)


func test_draw_call_average() -> void:
	var sampler := PerfSampler.new()
	sampler.add_frame(0.01, 100, 10, 1000)
	sampler.add_frame(0.01, 300, 30, 3000)
	var summary := sampler.summary()
	assert_eq(summary.avg_draw_calls, 200.0)
	assert_eq(summary.avg_objects, 20.0)
	assert_eq(summary.avg_primitives, 2000.0)


func test_format_names_the_numbers() -> void:
	var sampler := PerfSampler.new()
	sampler.add_frame(0.01, 100, 10, 2_000_000)
	var line := PerfSampler.format(sampler.summary())
	assert_string_contains(line, "avg 100.0 fps")
	assert_string_contains(line, "100 draws")
	assert_string_contains(line, "2.0 M prims")


func test_percentiles_use_nearest_rank_without_changing_samples() -> void:
	assert_eq(RenderSamples.percentile_ms(PackedFloat64Array(), 0.99), -1.0)
	var values := PackedFloat64Array([8, 1, 2, 3])
	assert_eq(RenderSamples.percentile_ms(values, 0.95), 8.0)
	assert_eq(RenderSamples.percentile_ms(values, 0.5), 2.0)
	assert_eq(values[0], 8.0)


func test_render_times_ignore_unavailable_measurements_independently() -> void:
	var samples := RenderSamples.new()
	samples.add_render(2.0, 0.0)
	samples.add_render(-1.0, NAN)
	var report := samples.summary()
	assert_eq(report.gpu_count, 0)
	assert_null(report.gpu_ms)
	assert_eq(report.cpu_count, 1)
	assert_eq(report.cpu_ms.p95, 2.0)
	samples.add_render(INF, 4.0)
	assert_eq(samples.summary().gpu_ms.p99, 4.0)
	assert_eq(samples.summary().cpu_count, 1)


func test_frame_percentiles_use_milliseconds_and_preserve_low_fps() -> void:
	var sampler := PerfSampler.new()
	for i in range(1, 101):
		sampler.add_frame(i / 1000.0, 0, 0, 0)
	var summary := sampler.summary()
	assert_almost_eq(summary.frame_ms.p50, 50.0, 0.001)
	assert_almost_eq(summary.frame_ms.p95, 95.0, 0.001)
	assert_almost_eq(summary.frame_ms.p99, 99.0, 0.001)
	assert_almost_eq(summary.low_1_percent_fps, 10.0, 0.001)
