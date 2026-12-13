extends Node3D
## The world scenes' shared script (diorama and overworld): FPS/triangle/cube overlay plus two
## command-line modes for checking the look without a person:
##   -- --screenshot=<png> [--yaw=<deg>] [--pitch=<deg>] [--distance=<m>] [--target=<x>,<z>]
##   -- --fps-report=<seconds> [--spot=<name>]   logs FPS, draw calls and memory (vsync off)
##      after a warm-up, then quits
##   -- --agents=<sheep>,<villagers>   overrides the overworld's agent counts
##   -- --time=<hour>   starts the overworld's lighting at that hour (e.g. 23 for night)
##   -- --season=<value>   0 spring, 1 summer, 2 autumn, 3 winter (fractions blend)
##   -- --map-size=<voxels>   rebuilds a streaming world at that size (e.g. 20000 for 1 km)

const FPS_WARMUP_SECONDS := 3.0
const DEFAULT_REPORT_SECONDS := 8.0
const BYTES_PER_MEGABYTE := 1_048_576.0

var _options: Dictionary = {}
var _elapsed := 0.0
var _sampler := PerfSampler.new()

@onready var _camera: OrbitCamera = $Camera
@onready var _label: Label = $Hud/FpsLabel
@onready var _generator: DioramaGenerator = $DioramaGenerator
@onready var _director: AgentDirector = get_node_or_null("AgentDirector")


func _ready() -> void:
	_options = CliOptions.parse(OS.get_cmdline_user_args())
	_apply_map_size()
	_apply_camera_options()
	_apply_time_of_day()
	_apply_season()
	_start_agents()
	if _options.has("screenshot"):
		_screenshot_when_ready.call_deferred()
	if _options.has("fps-report"):
		# Uncapped, so the report shows the headroom above 60 instead of the vsync limit.
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)


func _process(delta: float) -> void:
	var fps := Engine.get_frames_per_second()
	var triangles := Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)
	_label.text = "%d FPS · %.1f M triangles · %s" % [fps, triangles / 1_000_000.0, _world_size()]
	var streamer := _streamer()
	if streamer != null:
		streamer.focus = Vector2(_camera.target.x, _camera.target.z)
	if _director != null:
		_director.set_focus(Vector2(_camera.target.x, _camera.target.z))
	if _options.has("fps-report"):
		_track_fps(delta, report_seconds(_options))


func _start_agents() -> void:
	if _director == null or _generator.last_plan == null:
		return
	var counts := agent_counts(_options, Vector2i(_director.sheep_count, _director.npc_count))
	_director.sheep_count = counts.x
	_director.npc_count = counts.y
	_director.start(_generator.last_plan, _generator.params)


func _apply_time_of_day() -> void:
	var hour := time_of_day(_options)
	var lighting := get_node_or_null("Lighting")
	if hour >= 0.0 and lighting != null and "time_of_day" in lighting:
		lighting.set("time_of_day", hour)


func _streamer() -> WorldStreamer:
	return _generator.get_node_or_null("WorldStreamer") as WorldStreamer


## Streaming worlds count regions, the others the cubes they draw.
func _world_size() -> String:
	var streamer := _streamer()
	if streamer != null:
		return "%d regions" % streamer.loaded_regions().size()
	var cubes: int = _generator.last_stats.get("cubes", 0)
	return "%.1f M cubes" % (cubes / 1_000_000.0)


## Whether every region in view is in the scene; always true without streaming.
func _view_complete() -> bool:
	var streamer := _streamer()
	return streamer == null or (streamer.pending_in_view() == 0 and not streamer.busy())


func _screenshot_when_ready() -> void:
	while not _view_complete():
		await get_tree().process_frame
	CliOptions.save_screenshot_and_quit(get_tree(), get_viewport(), _options.screenshot)


func _apply_map_size() -> void:
	var size := int(String(_options.get("map-size", "0")))
	if size > 0 and "map_size" in _generator.params:
		_generator.params.set("map_size", size)
		_generator.generate()


func _apply_season() -> void:
	var value := season_of(_options)
	var clock := get_node_or_null("SeasonClock") as SeasonClock
	if value >= 0.0 and clock != null:
		clock.set_season(value)


## The season from --season=<value>; -1 when absent or not a number.
static func season_of(options: Dictionary) -> float:
	var value := String(options.get("season", ""))
	return float(value) if value.is_valid_float() else -1.0


## The hour from --time=<hour>; -1 when absent or not a number.
static func time_of_day(options: Dictionary) -> float:
	var value := String(options.get("time", ""))
	return float(value) if value.is_valid_float() else -1.0


## Sheep and villagers from --agents=<sheep>,<villagers>, else the scene's counts.
static func agent_counts(options: Dictionary, default: Vector2i) -> Vector2i:
	var parts := String(options.get("agents", "")).split(",")
	if parts.size() != 2 or not parts[0].is_valid_int() or not parts[1].is_valid_int():
		return default
	return Vector2i(int(parts[0]), int(parts[1]))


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


static func report_seconds(options: Dictionary) -> float:
	var value := String(options.get("fps-report", ""))
	return float(value) if value.is_valid_float() else DEFAULT_REPORT_SECONDS


static func spot_name(options: Dictionary) -> String:
	return String(options.get("spot", "default"))


func _track_fps(delta: float, duration: float) -> void:
	if not _view_complete():
		return
	_elapsed += delta
	if _elapsed < FPS_WARMUP_SECONDS:
		return
	_sampler.add_frame(
		delta,
		int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)),
		int(Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME)),
		int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))
	)
	if _elapsed >= FPS_WARMUP_SECONDS + duration:
		Log.info(_report_line(), "Perf")
		get_tree().quit()


func _report_line() -> String:
	var video := Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / BYTES_PER_MEGABYTE
	var static_memory := Performance.get_monitor(Performance.MEMORY_STATIC) / BYTES_PER_MEGABYTE
	var simulation := _director.last_step_ms() if _director != null else 0.0
	return (
		"%s | %s | vram %d MB | static %d MB | sim %.2f ms"
		% [
			spot_name(_options),
			PerfSampler.format(_sampler.summary()),
			video,
			static_memory,
			simulation
		]
	)
