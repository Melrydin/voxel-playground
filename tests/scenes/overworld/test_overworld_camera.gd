extends GutTest
## The game camera drives over the map with WASD in screen directions and never leaves it,
## whether it is driven by keys or dragged with the mouse.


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


## Tilted flat at the map edge the camera sat inside the edge mist and the whole picture went
## grey. Every reachable camera position must stay outside the mist walls.
func test_camera_never_enters_the_edge_mist() -> void:
	var scene := (load("res://scenes/overworld/overworld.tscn") as PackedScene).instantiate()
	var camera := scene.get_node("Camera") as OverworldCamera
	var lighting := scene.get_node("Lighting")
	var walls: Array[AABB] = []
	for wall: FogVolume in lighting.find_children("EdgeMist*", "FogVolume", false, false):
		walls.append(AABB(wall.position - wall.size / 2.0, wall.size))
	assert_eq(walls.size(), 4)
	var corners := [
		camera.bounds.position,
		camera.bounds.end,
		Vector2(camera.bounds.position.x, camera.bounds.end.y)
	]
	for corner: Vector2 in corners:
		for pitch in [camera.min_pitch, camera.max_pitch]:
			for range_m in [
				camera.min_distance,
				(camera.min_distance + camera.max_distance) / 2.0,
				camera.max_distance
			]:
				for yaw in range(0, 360, 30):
					var target := Vector3(corner.x, camera.target.y, corner.y)
					var origin := OrbitCamera.compute_transform(target, yaw, pitch, range_m).origin
					for wall in walls:
						assert_false(
							wall.has_point(origin),
							"pitch %s, distance %s, yaw %s at %s" % [pitch, range_m, yaw, corner]
						)
	scene.free()
