class_name OverworldCamera
extends OrbitCamera
## The game camera: W/A/S/D drive the target over the map in screen directions, faster when
## zoomed out, so a key press covers about the same part of the picture at any zoom.


## Ground step for one frame: input.x is right on screen, input.y up on screen.
static func move_step(input: Vector2, yaw: float, speed: float, delta: float) -> Vector3:
	var direction := input.limit_length(1.0)
	var turn := deg_to_rad(yaw)
	var right := Vector3(cos(turn), 0.0, -sin(turn))
	var up_screen := Vector3(-sin(turn), 0.0, -cos(turn))
	return (right * direction.x + up_screen * direction.y) * speed * delta


func fit_to_map(size_m: float) -> void:
	var margin := minf(20.0, size_m * 0.5)
	bounds = Rect2(Vector2.ONE * margin, Vector2.ONE * (size_m - 2.0 * margin))
	_apply()


func _apply() -> void:
	# A map narrower than both margins has a single valid target.
	if bounds.size == Vector2.ZERO and bounds.position != Vector2.ZERO:
		target.x = bounds.position.x
		target.z = bounds.position.y
	super._apply()


func _process(delta: float) -> void:
	if input_locked:
		return
	var input := Vector2(
		float(Input.is_physical_key_pressed(KEY_D)) - float(Input.is_physical_key_pressed(KEY_A)),
		float(Input.is_physical_key_pressed(KEY_W)) - float(Input.is_physical_key_pressed(KEY_S))
	)
	if input.is_zero_approx():
		return
	target += move_step(input, yaw_deg, distance * OrbitCamera.SPEED_PER_DISTANCE, delta)
	_apply()
