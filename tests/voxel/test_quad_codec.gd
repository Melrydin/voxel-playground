extends GutTest
## The eight-byte rectangle format is the contract between the packed chunk output and the GPU
## prototype, so the exact bits and the rejection of anything outside the layout are pinned here.

const AO_ZERO := [0, 0, 0, 0]


func _pack(
	cell: Vector3i, size: Vector2i, face: int, column: int, ao: Array, flip: bool
) -> PackedByteArray:
	return QuadCodec.pack(cell, size, face, column, PackedInt32Array(ao), flip)


func _assert_round_trip(
	cell: Vector3i, size: Vector2i, face: int, column: int, ao: Array, flip: bool
) -> void:
	var data := QuadCodec.unpack(_pack(cell, size, face, column, ao, flip))
	assert_false(data.is_empty(), "packed %s %s face %d must unpack" % [cell, size, face])
	if data.is_empty():
		return
	assert_eq(data.cell, cell)
	assert_eq(data.size, size)
	assert_eq(data.face, face)
	assert_eq(data.column, column)
	assert_eq(data.ao, PackedInt32Array(ao))
	assert_eq(data.flip, flip)


# Kleinste gültige Fläche
func test_perf_21_1() -> void:
	var bytes := QuadCodec.pack(
		Vector3i.ZERO, Vector2i.ONE, 0, 1, PackedInt32Array([0, 0, 0, 0]), false
	)
	assert_eq(bytes.hex_encode(), "0000000001000000")


# Größte Spalte und AO-Reihenfolge
func test_perf_21_2() -> void:
	var data := QuadCodec.unpack(
		QuadCodec.pack(
			Vector3i.ZERO, Vector2i(32, 32), 5, 255, PackedInt32Array([0, 1, 2, 3]), true
		)
	)
	assert_eq(data.column, 255)
	assert_eq(data.ao, PackedInt32Array([0, 1, 2, 3]))
	assert_true(data.flip)


# Ungültige Richtung
func test_perf_21_3() -> void:
	assert_true(_pack(Vector3i.ZERO, Vector2i.ONE, 6, 1, AO_ZERO, false).is_empty())


func test_bit_layout_of_every_field() -> void:
	var bytes := _pack(Vector3i(1, 2, 3), Vector2i(4, 5), 3, 7, [1, 2, 3, 1], true)
	assert_eq(bytes.hex_encode(), "418c411607790000")


func test_every_direction_with_both_diagonals() -> void:
	for face in 6:
		var u_axis: int = GreedyFaces.U_AXIS[face]
		var v_axis: int = GreedyFaces.V_AXIS[face]
		var origin := Vector3i(5, 6, 7)
		origin[u_axis] = 0
		origin[v_axis] = 0
		_assert_round_trip(origin, Vector2i(32, 32), face, 1, [0, 1, 2, 3], false)
		var corner := origin
		corner[u_axis] = 31
		corner[v_axis] = 31
		_assert_round_trip(corner, Vector2i.ONE, face, 255, [3, 2, 1, 0], true)
		var u_edge := origin
		u_edge[u_axis] = 31
		_assert_round_trip(u_edge, Vector2i(1, 32), face, 9, AO_ZERO, false)
		var v_edge := origin
		v_edge[v_axis] = 31
		_assert_round_trip(v_edge, Vector2i(32, 1), face, 9, AO_ZERO, true)


func test_cell_31_with_size_one_on_every_axis() -> void:
	for face in 6:
		_assert_round_trip(Vector3i(31, 31, 31), Vector2i.ONE, face, 2, [1, 1, 1, 1], false)


func test_rectangle_past_the_chunk_end_is_rejected() -> void:
	for face in 6:
		var cell := Vector3i.ZERO
		cell[GreedyFaces.U_AXIS[face]] = 31
		assert_true(
			_pack(cell, Vector2i(2, 1), face, 1, AO_ZERO, false).is_empty(),
			"u overflow, face %d" % face
		)
		cell = Vector3i.ZERO
		cell[GreedyFaces.V_AXIS[face]] = 31
		assert_true(
			_pack(cell, Vector2i(1, 2), face, 1, AO_ZERO, false).is_empty(),
			"v overflow, face %d" % face
		)


func test_normal_axis_may_sit_at_31() -> void:
	_assert_round_trip(Vector3i(31, 0, 0), Vector2i(32, 32), 0, 1, AO_ZERO, false)


func test_pack_rejects_out_of_range_inputs() -> void:
	var rejected: Array[PackedByteArray] = [
		_pack(Vector3i(-1, 0, 0), Vector2i.ONE, 0, 1, AO_ZERO, false),
		_pack(Vector3i(0, 32, 0), Vector2i.ONE, 0, 1, AO_ZERO, false),
		_pack(Vector3i.ZERO, Vector2i(0, 1), 0, 1, AO_ZERO, false),
		_pack(Vector3i.ZERO, Vector2i(1, 33), 0, 1, AO_ZERO, false),
		_pack(Vector3i.ZERO, Vector2i.ONE, -1, 1, AO_ZERO, false),
		_pack(Vector3i.ZERO, Vector2i.ONE, 0, 0, AO_ZERO, false),
		_pack(Vector3i.ZERO, Vector2i.ONE, 0, 256, AO_ZERO, false),
		_pack(Vector3i.ZERO, Vector2i.ONE, 0, 1, [0, 0, 0, 4], false),
		_pack(Vector3i.ZERO, Vector2i.ONE, 0, 1, [0, 0, -1, 0], false),
		_pack(Vector3i.ZERO, Vector2i.ONE, 0, 1, [0, 0, 0], false),
		_pack(Vector3i.ZERO, Vector2i.ONE, 0, 1, [0, 0, 0, 0, 0], false),
	]
	for index in rejected.size():
		assert_true(rejected[index].is_empty(), "case %d must be rejected" % index)


func test_unpack_rejects_wrong_length() -> void:
	var valid := _pack(Vector3i.ZERO, Vector2i.ONE, 0, 1, AO_ZERO, false)
	assert_true(QuadCodec.unpack(PackedByteArray()).is_empty())
	assert_true(QuadCodec.unpack(valid.slice(0, 7)).is_empty())
	var long := valid.duplicate()
	long.append(0)
	assert_true(QuadCodec.unpack(long).is_empty())


func test_unpack_rejects_reserved_bits() -> void:
	var valid := _pack(Vector3i.ZERO, Vector2i.ONE, 0, 1, AO_ZERO, false)
	for bit in [29, 30, 31]:
		var bytes := valid.duplicate()
		bytes.encode_u32(0, bytes.decode_u32(0) | (1 << bit))
		assert_true(QuadCodec.unpack(bytes).is_empty(), "word 0 bit %d" % bit)
	for bit in [16, 24, 31]:
		var bytes := valid.duplicate()
		bytes.encode_u32(4, bytes.decode_u32(4) | (1 << bit))
		assert_true(QuadCodec.unpack(bytes).is_empty(), "word 1 bit %d" % bit)


func test_unpack_rejects_out_of_range_fields() -> void:
	var valid := _pack(Vector3i.ZERO, Vector2i.ONE, 0, 1, AO_ZERO, false)
	var bad_face := valid.duplicate()
	bad_face.encode_u32(0, 6 << 25)
	assert_true(QuadCodec.unpack(bad_face).is_empty(), "face 6")
	var bad_face_seven := valid.duplicate()
	bad_face_seven.encode_u32(0, 7 << 25)
	assert_true(QuadCodec.unpack(bad_face_seven).is_empty(), "face 7")
	var zero_column := valid.duplicate()
	zero_column.encode_u32(4, 0)
	assert_true(QuadCodec.unpack(zero_column).is_empty(), "column 0")
	var past_end := valid.duplicate()
	past_end.encode_u32(0, (31 << 10) | (1 << 15))
	assert_true(QuadCodec.unpack(past_end).is_empty(), "z 31 plus width 2 leaves the chunk")


func test_random_round_trips_keep_every_field() -> void:
	var random := RandomNumberGenerator.new()
	random.seed = 1
	for _round in 1000:
		var face := random.randi_range(0, 5)
		var cell := Vector3i(
			random.randi_range(0, 31), random.randi_range(0, 31), random.randi_range(0, 31)
		)
		var width := random.randi_range(1, 32 - cell[GreedyFaces.U_AXIS[face]])
		var height := random.randi_range(1, 32 - cell[GreedyFaces.V_AXIS[face]])
		var ao := [
			random.randi_range(0, 3),
			random.randi_range(0, 3),
			random.randi_range(0, 3),
			random.randi_range(0, 3)
		]
		_assert_round_trip(
			cell,
			Vector2i(width, height),
			face,
			random.randi_range(1, 255),
			ao,
			random.randi() % 2 == 0
		)


# Normale Diagonale
func test_perf_22_1() -> void:
	assert_eq(QuadGeometry.corner_order(false), PackedInt32Array([0, 1, 2, 0, 2, 3]))


# Gedrehte Diagonale
func test_perf_22_2() -> void:
	assert_eq(QuadGeometry.corner_order(true), PackedInt32Array([1, 2, 3, 1, 3, 0]))


# Positive Zellgrenze
func test_perf_22_3() -> void:
	var bytes := QuadCodec.pack(
		Vector3i(31, 0, 0), Vector2i.ONE, 0, 1, PackedInt32Array([3, 3, 3, 3]), false
	)
	var corners := QuadGeometry.corners(bytes)
	assert_eq(corners.size(), 4)
	for corner in corners:
		assert_eq(corner.x, 32.0)


func test_corners_of_malformed_records_are_empty() -> void:
	assert_true(QuadGeometry.corners(PackedByteArray([1, 2, 3])).is_empty())


func test_geometry_matches_face_axes_for_every_direction_and_diagonal() -> void:
	for face in QuadCodec.FACE_COUNT:
		for size in [Vector2i(3, 2), Vector2i.ONE]:
			for ao in [[2, 2, 2, 2], [3, 1, 2, 0]]:
				for flip in [false, true]:
					_assert_geometry(face, size, ao, flip)


func _assert_geometry(face: int, size: Vector2i, ao: Array, flip: bool) -> void:
	var cell := Vector3i(4, 5, 6)
	var bytes := QuadCodec.pack(cell, size, face, 7, PackedInt32Array(ao), flip)
	var data := {
		"opaque": bytes,
		"emissive": PackedByteArray(),
		"water": PackedByteArray(),
		"variations": {7: 0.5},
		"requires_classic": false,
	}
	var arrays: Array = PackedChunk.expand(data, 1.0).opaque
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var expected_corners := _expected_corners(face, cell, size)
	var expected_order := PackedInt32Array([1, 2, 3, 1, 3, 0] if flip else [0, 1, 2, 0, 2, 3])
	var label := "face %d size %s flip %s" % [face, size, flip]
	assert_eq(QuadGeometry.corners(bytes), expected_corners, label)
	assert_eq(QuadGeometry.corner_order(flip), expected_order, label)
	assert_eq(vertices, expected_corners, label)
	assert_eq(indices, expected_order, label)
	var colors: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
	var shade: float = VoxelMesher.FACES[face][3]
	for corner in 4:
		var expected: float = shade * VoxelMesher.AO_CURVE[ao[corner]]
		assert_almost_eq(colors[corner].r, expected, 0.0001, "%s AO %d" % [label, corner])


func _expected_corners(face: int, cell: Vector3i, size: Vector2i) -> PackedVector3Array:
	var normal: Vector3i = VoxelMesher.FACES[face][0]
	var u_axis: Vector3i = VoxelMesher.FACES[face][1]
	var v_axis: Vector3i = VoxelMesher.FACES[face][2]
	var low := cell + normal.max(Vector3i.ZERO)
	var corners := PackedVector3Array()
	for signs in VoxelMesher.CORNER_SIGNS:
		var width := size.x if signs.x > 0 else 0
		var height := size.y if signs.y > 0 else 0
		corners.append(Vector3(low + u_axis * width + v_axis * height))
	return corners
