extends GutTest


# Kein Gerät
func test_perf_22_4() -> void:
	assert_false(QuadDraw.can_run(null))


# Unvollständiger Datensatz
func test_perf_22_5() -> void:
	assert_eq(QuadDraw.draw_count(PackedByteArray([1, 2])), 0)


func test_draw_count_accepts_an_empty_stream() -> void:
	assert_eq(QuadDraw.draw_count(PackedByteArray()), 0)


func test_draw_count_accepts_multiple_records() -> void:
	var ao := PackedInt32Array([0, 1, 2, 3])
	var bytes := QuadCodec.pack(Vector3i.ZERO, Vector2i.ONE, 0, 1, ao, false)
	bytes.append_array(QuadCodec.pack(Vector3i.ONE, Vector2i.ONE, 3, 2, ao, true))
	assert_eq(QuadDraw.draw_count(bytes), 2)


func test_release_twice_without_setup_is_safe() -> void:
	var draw := QuadDraw.new()
	draw.release()
	draw.release()
	assert_eq(draw.upload(false), -1)
	assert_null(draw.read_color(false))


func test_prepare_requires_setup() -> void:
	var draw := QuadDraw.new()
	assert_false(draw.prepare(VoxelGrid.new(), DefaultPalette.build(), [], 1.0))
	assert_push_error("prepare requires a successful setup")


func test_probe_rejects_remapped_local_palette() -> void:
	var palette := DefaultPalette.build()
	assert_true(QuadDraw.is_world_palette(palette))
	palette.color_ids = PackedInt32Array([0, 3])
	assert_false(QuadDraw.is_world_palette(palette))


func test_reference_encoding_aborts_on_non_axis_normal() -> void:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3.ZERO])
	arrays[Mesh.ARRAY_COLOR] = PackedColorArray([Color.WHITE])
	arrays[Mesh.ARRAY_NORMAL] = PackedVector3Array([Vector3.UP + Vector3.RIGHT])
	arrays[Mesh.ARRAY_TEX_UV] = PackedVector2Array([Vector2(0, 1)])
	assert_true(QuadDraw.encode_reference_vertices(arrays, false).is_empty())
	assert_push_error("invalid reference face normal")
