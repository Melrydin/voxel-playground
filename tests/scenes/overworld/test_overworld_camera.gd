extends GutTest
## The game camera drives over the map with WASD in screen directions and never leaves it,
## whether it is driven by keys or dragged with the mouse.

const OVERWORLD := preload("res://demo/scenes/overworld/overworld.tscn")


func test_w_moves_up_on_screen() -> void:
	var step := OverworldCamera.move_step(Vector2(0, 1), 0.0, 10.0, 0.5)
	assert_almost_eq(step, Vector3(0, 0, -5), Vector3.ONE * 0.001)


func test_d_moves_right_on_screen_for_any_yaw() -> void:
	for yaw in [0.0, 35.0, 90.0, -120.0]:
		var camera := OrbitCamera.compute_transform(Vector3.ZERO, yaw, -55.0, 30.0)
		var step := OverworldCamera.move_step(Vector2(1, 0), yaw, 1.0, 1.0)
		var screen_right := Vector3(camera.basis.x.x, 0, camera.basis.x.z).normalized()
		assert_almost_eq(step, screen_right, Vector3.ONE * 0.001, "yaw %s" % yaw)
		assert_almost_eq(step.y, 0.0, 0.0001, "stays on the ground plane")


func test_diagonal_is_not_faster() -> void:
	var step := OverworldCamera.move_step(Vector2(1, 1), 20.0, 4.0, 1.0)
	assert_almost_eq(step.length(), 4.0, 0.001)


func test_pan_is_clamped_to_bounds() -> void:
	var camera := OverworldCamera.new()
	camera.bounds = Rect2(10, 10, 80, 80)
	camera.target = Vector3(-50, 2, 200)
	add_child_autofree(camera)
	assert_almost_eq(camera.target, Vector3(10, 2, 90), Vector3.ONE * 0.001)


func test_distance_range_is_its_own() -> void:
	var camera := OverworldCamera.new()
	camera.min_distance = 18.0
	camera.max_distance = 60.0
	add_child_autofree(camera)
	camera.set_distance(500.0)
	assert_eq(camera.distance, 60.0)
	camera.set_distance(1.0)
	assert_eq(camera.distance, 18.0)


func test_wheel_zooms_the_game_camera_between_ten_and_seventy_metres() -> void:
	var scene := OVERWORLD.instantiate()
	var camera := scene.get_node("Camera") as OverworldCamera
	scene.remove_child(camera)
	scene.free()
	add_child_autofree(camera)
	var wheel := InputEventMouseButton.new()
	wheel.pressed = true
	wheel.button_index = MOUSE_BUTTON_WHEEL_DOWN
	var start := camera.distance
	camera._unhandled_input(wheel)
	assert_gt(camera.distance, start)
	for step in 30:
		camera._unhandled_input(wheel)
	assert_eq(camera.distance, 70.0)
	wheel.button_index = MOUSE_BUTTON_WHEEL_UP
	for step in 30:
		camera._unhandled_input(wheel)
	assert_eq(camera.distance, 10.0)
	assert_almost_eq(camera.position.distance_to(camera.target), 10.0, 0.001)
	assert_gt(camera.pitch_deg, -50.0)


## Tilted flat at the map edge the camera sat inside the edge mist and the whole picture went
## grey. Every reachable camera position must stay outside the mist walls.
func test_camera_never_enters_the_edge_mist() -> void:
	var scene := OVERWORLD.instantiate()
	var camera := scene.get_node("Camera") as OverworldCamera
	var lighting := scene.get_node("Lighting")
	var walls: Array[AABB] = []
	for wall: FogVolume in lighting.find_children("EdgeMist*", "FogVolume", false, false):
		walls.append(AABB(wall.position - wall.size / 2.0, wall.size))
	assert_eq(walls.size(), 4)
	var corners := [
		camera.bounds.position,
		camera.bounds.end,
		Vector2(camera.bounds.position.x, camera.bounds.end.y),
		Vector2(camera.bounds.end.x, camera.bounds.position.y)
	]
	for corner: Vector2 in corners:
		for pitch in [camera.min_pitch, camera.max_pitch]:
			for range_m in range(roundi(camera.min_distance), roundi(camera.max_distance) + 1):
				for yaw in range(0, 360, 30):
					var target := Vector3(corner.x, camera.target.y, corner.y)
					var origin := OrbitCamera.compute_transform(target, yaw, pitch, range_m).origin
					for wall in walls:
						assert_false(
							wall.has_point(origin),
							"pitch %s, distance %s, yaw %s at %s" % [pitch, range_m, yaw, corner]
						)
	scene.free()


func test_camera_bounds_follow_map() -> void:
	var camera := OverworldCamera.new()
	add_child_autofree(camera)
	camera.fit_to_map(1000.0)
	camera.target = Vector3(997, 2, -10)
	camera.set_pitch(-55.0)
	assert_eq(camera.bounds, Rect2(20, 20, 960, 960))
	assert_eq(camera.target, Vector3(980, 2, 20))
	camera.fit_to_map(10.0)
	assert_eq(camera.target, Vector3(5, 2, 5))


func test_far_camera_includes_ground_beyond_default_streaming_radius() -> void:
	var viewport := SubViewport.new()
	viewport.size = Vector2i(960, 540)
	add_child_autofree(viewport)
	var camera := OverworldCamera.new()
	camera.target = Vector3(50, 2, 78)
	camera.distance = 70.0
	camera.pitch_deg = -35.0
	viewport.add_child(camera)
	await get_tree().process_frame
	var area := camera.ground_view_bounds()
	assert_lt(area.position.y, 13.0)
	assert_true(area.has_point(Vector2(50, 8)))
