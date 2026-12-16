extends GutTest
## A face may only be skipped when it faces away from the camera for every point it can lie on.
## Bits 0 to 5 are +X, -X, +Y, -Y, +Z, -Z, the order of VoxelMesher.FACES.

const ALL := 63
const UNIT := AABB(Vector3.ZERO, Vector3.ONE)


func test_perf_19_1() -> void:
	assert_eq(FaceVisibility.mask(UNIT, Vector3.ONE * 0.5), ALL, "camera inside")


func test_perf_19_2() -> void:
	assert_eq(FaceVisibility.mask(UNIT, Vector3(0.5, 2, 0.5)), 55, "above the middle drops -Y")


func test_perf_19_3() -> void:
	assert_eq(FaceVisibility.mask(UNIT, Vector3.ONE), ALL, "on the boundary nothing is dropped")


func test_every_axis_drops_its_far_direction() -> void:
	var expected := {
		Vector3(3, 0.5, 0.5): ALL & ~(1 << 1),
		Vector3(-2, 0.5, 0.5): ALL & ~(1 << 0),
		Vector3(0.5, 3, 0.5): ALL & ~(1 << 3),
		Vector3(0.5, -2, 0.5): ALL & ~(1 << 2),
		Vector3(0.5, 0.5, 3): ALL & ~(1 << 5),
		Vector3(0.5, 0.5, -2): ALL & ~(1 << 4),
	}
	for eye: Vector3 in expected:
		assert_eq(FaceVisibility.mask(UNIT, eye), expected[eye], "eye %s" % eye)


func test_all_eight_corners_drop_three_directions() -> void:
	for corner in 8:
		var sign := Vector3(
			1.0 if corner & 1 else -1.0, 1.0 if corner & 2 else -1.0, 1.0 if corner & 4 else -1.0
		)
		var eye := Vector3.ONE * 0.5 + sign * 4.0
		assert_eq(_popcount(FaceVisibility.mask(UNIT, eye)), 3, "corner %d" % corner)


func test_invalid_bounds_keep_everything() -> void:
	assert_eq(FaceVisibility.mask(AABB(Vector3.ZERO, Vector3(-1, 1, 1)), Vector3(9, 9, 9)), ALL)
	assert_eq(FaceVisibility.mask(UNIT, Vector3(INF, 0, 0)), ALL, "no finite eye")
	assert_eq(FaceVisibility.mask(UNIT, Vector3(NAN, 0, 0)), ALL)


## A dropped direction must be back-facing for every point of the box: the dot product of the
## normal with the vector from the point to the eye is not positive.
func test_dropped_faces_face_away_from_every_box_point() -> void:
	var random := RandomNumberGenerator.new()
	random.seed = 1900
	var box := AABB(Vector3(-3, 1, 2), Vector3(4, 2, 6))
	for sample in 200:
		var eye := Vector3(
			random.randf_range(-20, 20), random.randf_range(-20, 20), random.randf_range(-20, 20)
		)
		var mask := FaceVisibility.mask(box, eye)
		for face in 6:
			if mask & (1 << face) != 0:
				continue
			var normal := Vector3(VoxelMesher.FACES[face][0])
			for corner in 8:
				var point := (
					box.position + box.size * Vector3(corner & 1, (corner >> 1) & 1, corner >> 2)
				)
				assert_lte(normal.dot(eye - point), 0.0, "face %d eye %s" % [face, eye])


func _popcount(mask: int) -> int:
	var count := 0
	for bit in 6:
		count += (mask >> bit) & 1
	return count
