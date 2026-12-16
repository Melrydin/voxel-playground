extends GutTest


# Kein Gerät
func test_perf_22_4() -> void:
	assert_false(QuadDraw.can_run(null))


# Unvollständiger Datensatz
func test_perf_22_5() -> void:
	assert_eq(QuadDraw.draw_count(PackedByteArray([1, 2])), 0)
