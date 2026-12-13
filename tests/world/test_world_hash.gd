extends GutTest
## Generation decisions hang on the coordinate, not on how many random numbers were drawn
## before, so a region built alone matches the same region in a full build.


func test_same_input_same_value() -> void:
	assert_eq(WorldHash.hash_int(1, 3, 7, 0), WorldHash.hash_int(1, 3, 7, 0))


func test_swapped_axes_differ() -> void:
	assert_ne(WorldHash.hash_int(1, 3, 7, 0), WorldHash.hash_int(1, 7, 3, 0))


func test_salt_and_seed_change_value() -> void:
	assert_ne(WorldHash.hash_int(1, 3, 7, 0), WorldHash.hash_int(1, 3, 7, 1))
	assert_ne(WorldHash.hash_int(1, 3, 7, 0), WorldHash.hash_int(2, 3, 7, 0))


func test_negative_coordinates_are_non_negative_hashes() -> void:
	for x in range(-20, 20):
		var value := WorldHash.hash_int(5, x, -x * 3, 2)
		assert_true(value >= 0 and value < 1 << 31, str(value))


func test_unit_is_in_range_and_spread() -> void:
	var total := 0.0
	var count := 0
	for z in 100:
		for x in 100:
			var value := WorldHash.unit(1, x, z, 4)
			assert_true(value >= 0.0 and value < 1.0)
			total += value
			count += 1
	assert_almost_eq(total / count, 0.5, 0.02)


func test_range_int_hits_both_ends() -> void:
	var seen := {}
	for x in 1000:
		seen[WorldHash.range_int(1, x, 0, 9, 0, 3)] = true
	assert_eq(seen.keys().size(), 4)
	assert_false(seen.has(4))
	assert_false(seen.has(-1))
