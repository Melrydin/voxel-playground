extends GutTest
## The clock may only swap the oak meshes when the leafless state flips, not every frame the
## season moves.


class CountingGenerator:
	extends DioramaGenerator
	var calls: Array[bool] = []

	func set_leafless(leafless: bool) -> void:
		calls.append(leafless)


func test_clock_flips_leaves_once() -> void:
	var generator := CountingGenerator.new()
	var clock := SeasonClock.new()
	clock.generator = generator
	for season in [2.0, 3.0, 3.2]:
		clock.set_season(season)
	assert_eq(generator.calls, [true] as Array[bool])
	clock.set_season(4.2)
	assert_eq(generator.calls, [true, false] as Array[bool])
	clock.free()
	generator.free()


func test_frozen_clock_keeps_its_season() -> void:
	var clock := SeasonClock.new()
	clock.set_season(1.5)
	clock._process(10.0)
	assert_eq(clock.season, 1.5)
	clock.year_seconds = 40.0
	clock._process(5.0)
	assert_almost_eq(clock.season, 2.0, 0.0001)
	clock.free()
