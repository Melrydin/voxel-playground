extends GutTest
## Spec budget: a full rebuild without cache stays under 30 s.


func test_full_generation_under_budget() -> void:
	var generator := DioramaGenerator.new()
	generator.params = DioramaParams.new()
	generator.use_cache = false
	watch_signals(generator)
	add_child_autofree(generator)
	var stats: Dictionary = get_signal_parameters(generator, "generated")[0]
	Log.info("full generation: %s" % stats, "Perf")
	assert_lt(stats.seconds, 30.0)
