class_name OrbitCamera
extends Camera3D
## Orbits around `target`: left drag rotates, wheel zooms, middle or right drag pans.

const MIN_PITCH := -85.0
const MAX_PITCH := -15.0
const MIN_DIST := 4.0
const MAX_DIST := 120.0
const ZOOM_FACTOR := 1.1
const ROTATE_SPEED := 0.3
const PAN_SPEED := 0.0015
## Metres per second the target may move per metre of camera distance (WASD speed).
const SPEED_PER_DISTANCE := 0.6
## The sharp band around the target, as factors of the camera distance.
const NEAR_BLUR_FACTOR := 0.75
const FAR_BLUR_FACTOR := 1.3
const BLUR_TRANSITION_FACTOR := 0.25
const BLUR_AMOUNT := 0.06

@export var target: Vector3
@export var distance: float = 45.0
@export var yaw_deg: float = 35.0
@export var pitch_deg: float = -40.0
## Blurs near and far like a miniature photo; the band follows the distance, so the target
## stays sharp whether the camera is close or far.
@export var tilt_shift := false
@export var min_pitch := MIN_PITCH
@export var max_pitch := MAX_PITCH
@export var min_distance := MIN_DIST
@export var max_distance := MAX_DIST
## Ground rectangle (x, z in metres) the target stays in; an empty one leaves it free.
@export var bounds := Rect2()
## A scripted ride (--route) drives the camera; mouse and keys then do nothing.
var input_locked := false


static func compute_transform(
	focus: Vector3, yaw: float, pitch: float, range_m: float
) -> Transform3D:
	var basis := Basis.from_euler(Vector3(deg_to_rad(pitch), deg_to_rad(yaw), 0.0))
	var origin := focus + basis.z * range_m
	return Transform3D(basis, origin)


func _ready() -> void:
	fov = 35.0
	_apply()


func set_pitch(degrees: float) -> void:
	pitch_deg = clampf(degrees, min_pitch, max_pitch)
	_apply()


func set_distance(meters: float) -> void:
	distance = clampf(meters, min_distance, max_distance)
	_apply()


## Stream the ground covered by the camera first, including the distant corners at wide zoom.
func ground_view_bounds() -> Rect2:
	var viewport_size := get_viewport().get_visible_rect().size
	var ground := Plane(Vector3.UP, target.y)
	var area := Rect2(Vector2(target.x, target.z), Vector2.ZERO)
	for corner in [
		Vector2.ZERO, Vector2(viewport_size.x, 0), Vector2(0, viewport_size.y), viewport_size
	]:
		var point: Variant = ground.intersects_ray(
			project_ray_origin(corner), project_ray_normal(corner)
		)
		if point is Vector3:
			area = area.expand(Vector2(point.x, point.z))
	return area


func _unhandled_input(event: InputEvent) -> void:
	if input_locked:
		return
	if event is InputEventMouseButton and event.pressed:
		_handle_wheel(event as InputEventMouseButton)
	elif event is InputEventMouseMotion:
		_handle_drag(event as InputEventMouseMotion)


func _handle_wheel(event: InputEventMouseButton) -> void:
	if event.button_index == MOUSE_BUTTON_WHEEL_UP:
		set_distance(distance / ZOOM_FACTOR)
	elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
		set_distance(distance * ZOOM_FACTOR)


func _handle_drag(event: InputEventMouseMotion) -> void:
	if event.button_mask & MOUSE_BUTTON_MASK_LEFT:
		yaw_deg -= event.relative.x * ROTATE_SPEED
		set_pitch(pitch_deg - event.relative.y * ROTATE_SPEED)
	elif event.button_mask & (MOUSE_BUTTON_MASK_MIDDLE | MOUSE_BUTTON_MASK_RIGHT):
		var flat_right := Vector3(global_basis.x.x, 0.0, global_basis.x.z).normalized()
		var flat_forward := Vector3(global_basis.z.x, 0.0, global_basis.z.z).normalized()
		var step := distance * PAN_SPEED
		target += (-flat_right * event.relative.x - flat_forward * event.relative.y) * step
		_apply()


func _apply() -> void:
	if bounds.has_area():
		target.x = clampf(target.x, bounds.position.x, bounds.end.x)
		target.z = clampf(target.z, bounds.position.y, bounds.end.y)
	if is_inside_tree():
		global_transform = compute_transform(target, yaw_deg, pitch_deg, distance)
	if tilt_shift:
		_update_blur()


func _update_blur() -> void:
	var blur := attributes as CameraAttributesPractical
	if blur == null:
		blur = CameraAttributesPractical.new()
		attributes = blur
	blur.dof_blur_near_enabled = true
	blur.dof_blur_far_enabled = true
	blur.dof_blur_near_distance = distance * NEAR_BLUR_FACTOR
	blur.dof_blur_far_distance = distance * FAR_BLUR_FACTOR
	blur.dof_blur_near_transition = distance * BLUR_TRANSITION_FACTOR
	blur.dof_blur_far_transition = distance * BLUR_TRANSITION_FACTOR
	blur.dof_blur_amount = BLUR_AMOUNT
