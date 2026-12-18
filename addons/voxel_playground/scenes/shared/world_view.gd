class_name WorldView
extends Node3D
## The minimal world view a host gets from the addon: it drives the WorldStreamer around the
## camera's target (focus, visible and prefetch area), keeps the AgentDirector's focus and
## view bounds in sync and applies the camera options
##   -- --target=<x>,<z> [--yaw=<deg>] [--pitch=<deg>] [--distance=<m>]
##   -- --screenshot=<png>   waits for the streamed view, saves the frame and quits
## The playground's demo scene subclasses it for its overlay, perf runs and routes.

const PREFETCH_SECONDS := 1.5

var _options: Dictionary = {}
var _started_at := 0
var _first_visible_ms := -1
var _prefetch_logged := false
var _last_focus := Vector2.INF

@onready var _camera: OrbitCamera = $Camera
@onready var _generator: WorldGenerator = $WorldGenerator
@onready var _director: AgentDirector = get_node_or_null("AgentDirector")


func _enter_tree() -> void:
	_started_at = Time.get_ticks_msec()
	_options = CliOptions.parse(OS.get_cmdline_user_args())


func _ready() -> void:
	_apply_camera_options()
	if _options.has("screenshot"):
		_screenshot_when_ready.call_deferred()


func _process(delta: float) -> void:
	var streamer := _streamer()
	if streamer != null:
		_update_streamer(streamer, delta)
		_log_first_view(streamer)
	if _director != null:
		_director.set_focus(Vector2(_camera.target.x, _camera.target.z))


## Milliseconds until every visible region was in the scene once; -1 before that.
func first_visible_ms() -> int:
	return _first_visible_ms


func _streamer() -> WorldStreamer:
	return _generator.get_node_or_null("WorldStreamer") as WorldStreamer


func _update_streamer(streamer: WorldStreamer, delta: float) -> void:
	var focus := Vector2(_camera.target.x, _camera.target.z)
	streamer.focus = focus
	streamer.visible_area = _camera.ground_view_bounds()
	if _director != null:
		_director.set_view_bounds(streamer.visible_area)
	streamer.prefetch_area = _predict_view(streamer.visible_area, focus - _last_focus, delta)
	_last_focus = focus


func _predict_view(view: Rect2, step: Vector2, delta: float) -> Rect2:
	var speed := _camera.distance * OrbitCamera.SPEED_PER_DISTANCE
	if delta <= 0.0 or step.length() > speed * delta * 1.1 or step.is_zero_approx():
		return Rect2()
	var ahead := Rect2(view.position + step * (PREFETCH_SECONDS / delta), view.size)
	return view.merge(ahead)


func _log_first_view(streamer: WorldStreamer) -> void:
	var seconds := (Time.get_ticks_msec() - _started_at) / 1000.0
	if _first_visible_ms < 0 and streamer.pending_visible() == 0:
		_first_visible_ms = Time.get_ticks_msec() - _started_at
		VoxelLog.info("first full view in %.2f s" % seconds, "Streaming")
	if not _prefetch_logged and streamer.pending_in_view() == 0:
		_prefetch_logged = true
		VoxelLog.info("initial prefetch complete in %.2f s" % seconds, "Streaming")


func _apply_camera_options() -> void:
	if _options.has("target"):
		var ground := String(_options.target).split(",")
		_camera.target = Vector3(float(ground[0]), _camera.target.y, float(ground[1]))
	if _options.has("yaw"):
		_camera.yaw_deg = float(_options.yaw)
	if _options.has("pitch"):
		_camera.set_pitch(float(_options.pitch))
	if _options.has("distance"):
		_camera.set_distance(float(_options.distance))
	# Only set_pitch and set_distance refresh the transform, so the new target and yaw need it.
	_camera.set_pitch(_camera.pitch_deg)


## Whether every region in view is in the scene; always true without streaming.
func _view_complete() -> bool:
	var streamer := _streamer()
	return streamer == null or (streamer.pending_in_view() == 0 and not streamer.busy())


func _screenshot_when_ready() -> void:
	while not _view_complete():
		await get_tree().process_frame
	CliOptions.save_screenshot_and_quit(get_tree(), get_viewport(), _options.screenshot)
