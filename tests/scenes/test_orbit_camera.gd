extends GutTest


func test_transform_looks_at_target() -> void:
	var target := Vector3(1, 2, 3)
	var transform := OrbitCamera.compute_transform(target, 35.0, -40.0, 10.0)
	assert_almost_eq(transform.origin.distance_to(target), 10.0, 0.001)
	var forward := -transform.basis.z
	assert_almost_eq(forward.dot((target - transform.origin).normalized()), 1.0, 0.001)
	assert_gt(transform.origin.y, 2.0, "negative pitch puts the camera above the target")


func test_pitch_and_distance_clamped() -> void:
	var camera := OrbitCamera.new()
	add_child_autofree(camera)
	camera.set_pitch(-10.0)
	assert_eq(camera.pitch_deg, OrbitCamera.MAX_PITCH)
	camera.set_pitch(-120.0)
	assert_eq(camera.pitch_deg, OrbitCamera.MIN_PITCH)
	camera.set_distance(500.0)
	assert_eq(camera.distance, OrbitCamera.MAX_DIST)
	camera.set_distance(0.1)
	assert_eq(camera.distance, OrbitCamera.MIN_DIST)


func test_setters_update_transform() -> void:
	var camera := OrbitCamera.new()
	add_child_autofree(camera)
	camera.target = Vector3(5, 0, 5)
	camera.set_distance(20.0)
	assert_almost_eq(camera.global_position.distance_to(Vector3(5, 0, 5)), 20.0, 0.001)
