extends GutTest

const Submission = preload("res://tools/perf/quad_submission.gd")


func test_perf_23_1() -> void:
	assert_true(QuadCommands.indexed(0).is_empty())


func test_perf_23_2() -> void:
	var bytes := QuadCommands.indexed(17)
	assert_eq(bytes.size(), 20)
	assert_eq(bytes.decode_u32(0), 6)
	assert_eq(bytes.decode_u32(4), 17)


func test_perf_23_3() -> void:
	var arena := QuadArena.new(2)
	assert_eq(arena.reserve(2), 0)
	arena.release_after(0, 3)
	arena.collect(2)
	assert_eq(arena.reserve(2), -1)
	arena.collect(3)
	assert_eq(arena.reserve(2), 0)


func test_perf_23_4() -> void:
	assert_eq(
		QuadCommands.visible_ids(PackedInt32Array([7, 9, 12]), PackedInt32Array([1, 0, 1]), 0),
		PackedInt32Array([7, 12])
	)


func test_perf_23_5() -> void:
	assert_false(QuadDraw.supports_indirect(null))


func test_command_trailing_fields_are_zero() -> void:
	var bytes := QuadCommands.indexed(5)
	for offset in [8, 12, 16]:
		assert_eq(bytes.decode_u32(offset), 0, "field at %d" % offset)


func test_first_fit_takes_the_lowest_fitting_gap() -> void:
	var arena := QuadArena.new(13)
	arena.reserve(2)
	var second := arena.reserve(3)
	arena.reserve(2)
	arena.release_after(second, 1)
	arena.collect(1)
	assert_eq(arena.reserve(4), 7, "a 3-wide gap cannot hold 4, so the tail serves it")
	assert_eq(arena.reserve(2), 2, "first fit picks the earlier gap")


func test_adjacent_free_ranges_coalesce() -> void:
	var arena := QuadArena.new(6)
	var first := arena.reserve(3)
	var second := arena.reserve(3)
	arena.release_after(second, 1)
	arena.release_after(first, 1)
	arena.collect(1)
	assert_eq(arena.reserve(6), 0, "both halves must merge into one block")


func test_reserve_rejects_empty_and_oversized_requests() -> void:
	var arena := QuadArena.new(4)
	assert_eq(arena.reserve(0), -1)
	assert_eq(arena.reserve(5), -1)
	assert_eq(arena.reserve(4), 0)


func test_unknown_release_is_rejected() -> void:
	var previous_level := Log.min_level
	Log.min_level = Log.Level.ERROR  # the two expected warnings would otherwise reach push_warning
	var arena := QuadArena.new(4)
	arena.reserve(2)
	arena.release_after(1, 1)
	arena.release_after(0, 1)
	arena.release_after(0, 1)
	Log.min_level = previous_level
	arena.collect(1)
	assert_eq(arena.reserve(4), 0, "only the one valid release freed anything")


func test_entry_byte_layout() -> void:
	var bytes := QuadCommands.entry(Vector3(1.5, 2.5, 3.5), 0.25, 40, 3, 1)
	assert_eq(bytes.size(), QuadCommands.ENTRY_SIZE)
	assert_eq(bytes.decode_float(0), 1.5)
	assert_eq(bytes.decode_float(4), 2.5)
	assert_eq(bytes.decode_float(8), 3.5)
	assert_eq(bytes.decode_float(12), 0.25)
	assert_eq(bytes.decode_u32(16), 40)
	assert_eq(bytes.decode_u32(20), 3)
	assert_eq(bytes.decode_u32(24), 1)
	assert_eq(bytes.decode_u32(28), 0)


func test_record_byte_offset_for_nonzero_arena_offset() -> void:
	assert_eq(QuadCommands.record_byte_offset(7), 56, "uploading at rectangle 7 starts at byte 56")


func test_record_index_follows_local_instance() -> void:
	assert_eq(QuadCommands.record_index(7, 0), 7)
	assert_eq(QuadCommands.record_index(7, 1), 8)


func test_entry_keeps_arena_offset_as_base_record() -> void:
	var bytes := QuadCommands.entry(Vector3.ZERO, 1.0, 7, 0, 0)
	assert_eq(bytes.decode_u32(16), 7)


func test_frame_ids_beyond_32_bits_are_not_narrowed() -> void:
	var arena := QuadArena.new(2)
	arena.reserve(2)
	arena.release_after(0, 2_147_483_648)
	arena.collect(2_147_483_647)
	assert_eq(arena.reserve(2), -1, "a completion one frame short must not free the block")
	arena.collect(2_147_483_648)
	assert_eq(arena.reserve(2), 0)


func _record_with_face(face: int) -> PackedByteArray:
	var record := PackedByteArray()
	record.resize(QuadCommands.RECORD_SIZE)
	record.encode_u32(0, face << 25)
	record.encode_u32(4, face + 100)
	return record


func test_filter_faces_keeps_only_masked_directions() -> void:
	var records := _record_with_face(0)
	records.append_array(_record_with_face(2))
	records.append_array(_record_with_face(5))
	var kept := Submission.filter_faces(records, (1 << 2) | (1 << 5))
	assert_eq(kept.size(), 2 * QuadCommands.RECORD_SIZE)
	assert_eq(kept.decode_u32(4), 102)
	assert_eq(kept.decode_u32(QuadCommands.RECORD_SIZE + 4), 105)


func test_filter_faces_with_all_faces_returns_input() -> void:
	var records := _record_with_face(3)
	assert_eq(Submission.filter_faces(records, Submission.ALL_FACES), records)


func test_select_visible_chunks_drops_chunks_outside_the_clip_volume() -> void:
	var keys: Array[Vector3i] = [
		Vector3i(0, 0, 0), Vector3i(-1, 0, 0), Vector3i(5, 0, 0), Vector3i(0, 0, 9)
	]
	var visible := Submission.select_visible_chunks(
		keys, Projection.IDENTITY, 1.0 / VoxelGrid.CHUNK_SIZE
	)
	assert_eq(visible, [Vector3i(0, 0, 0), Vector3i(-1, 0, 0)] as Array[Vector3i])
