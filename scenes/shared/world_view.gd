extends Node3D
## The world scenes' shared script (diorama and overworld): FPS/triangle/cube overlay plus two
## command-line modes for checking the look without a person:
##   -- --screenshot=<png> [--yaw=<deg>] [--pitch=<deg>] [--distance=<m>] [--target=<x>,<z>]
##   -- --fps-report=<seconds>   logs min/average FPS (vsync off) after a warm-up, then quits

const FPS_WARMUP_SECONDS := 3.0

var _options: Dictionary = {}
var _elapsed := 0.0
var _frames := 0
var _min_fps := INF

@onready var _camera: OrbitCamera = $Camera
@onready var _label: Label = $Hud/FpsLabel
@onready var _generator: DioramaGenerator = $DioramaGenerator


func _ready() -> void:
	_options = CliOptions.parse(OS.get_cmdline_user_args())
	_apply_camera_options()
	if _options.has("screenshot"):
		CliOptions.save_screenshot_and_quit.call_deferred(
			get_tree(), get_viewport(), _options.screenshot
		)
	if _options.has("fps-report"):
		# Uncapped, so the report shows the headroom above 60 instead of the vsync limit.
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)


func _process(delta: float) -> void:
	var fps := Engine.get_frames_per_second()
	var triangles := Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)
	var cubes: int = _generator.last_stats.get("cubes", 0)
	_label.text = (
		"%d FPS · %.1f M triangles · %.1f M cubes"
		% [fps, triangles / 1_000_000.0, cubes / 1_000_000.0]
	)
	if _options.has("fps-report"):
		_track_fps(delta, float(_options["fps-report"]))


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
	_camera.set_pitch(_camera.pitch_deg)


func _track_fps(delta: float, duration: float) -> void:
	_elapsed += delta
	if _elapsed < FPS_WARMUP_SECONDS:
		return
	_frames += 1
	_min_fps = minf(_min_fps, 1.0 / maxf(delta, 0.0001))
	if _elapsed >= FPS_WARMUP_SECONDS + duration:
		var average := _frames / duration
		Log.info("fps over %.0f s: min %.1f, avg %.1f" % [duration, _min_fps, average], "Perf")
		get_tree().quit()
