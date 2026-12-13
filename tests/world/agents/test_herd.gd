extends GutTest
## Every per-agent array must stay the same length, or the simulation reads one agent's
## speed for another's position.


func test_add_grows_all_arrays_together() -> void:
	var herd := Herd.new(&"sheep")
	var first := herd.add(Vector2(1, 2), 0.5)
	var second := herd.add(Vector2(3, 4), 1.0)
	assert_eq([first, second], [0, 1])
	assert_eq(herd.size(), 2)
	for values: Variant in [
		herd.headings,
		herd.speeds,
		herd.phases,
		herd.goals,
		herd.tiers,
		herd.waits,
		herd.pending,
		herd.actions
	]:
		assert_eq(values.size(), 2)
	assert_eq(herd.positions[1], Vector2(3, 4))
	assert_eq(herd.goals[1], Vector2(3, 4))
	assert_almost_eq(herd.headings[0], 0.5, 0.0001)
