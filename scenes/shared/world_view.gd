extends Node3D
## The overworld's view script: FPS/triangle/cube overlay plus two
## command-line modes for checking the look without a person:
##   -- --screenshot=<png> [--yaw=<deg>] [--pitch=<deg>] [--distance=<m>] [--target=<x>,<z>]
##   -- --fps-report=<seconds> [--spot=<name>]   logs FPS, draw calls and memory (vsync off)
##      after a warm-up, then quits
##   Add --perf-detail to --fps-report for viewport timings and streaming statistics.
##   -- --agents=<sheep>,<villagers>   overrides the overworld's agent counts
##   -- --time=<hour>   starts the overworld's lighting at that hour (e.g. 23 for night)
##   -- --weather=<name>   clear, overcast, rain, storm or snow
##   -- --season=<value>   0 spring, 1 summer, 2 autumn, 3 winter (fractions blend)
##   -- --map-size=<voxels>   starts the overworld at that size (e.g. 20000 for 1 km)
##   -- --terrain-rings=<0..5>   plans distant terrain tiles up to that level and logs counts (0 off)

const FPS_WARMUP_SECONDS := 3.0
const DEFAULT_REPORT_SECONDS := 8.0
const PREFETCH_SECONDS := 1.5
const BYTES_PER_MEGABYTE := 1_048_576.0

var _options: Dictionary = {}
var _elapsed := 0.0
var _started_at := 0
var _first_visible_ms := -1
var _prefetch_logged := false
var _last_focus := Vector2.INF
var _render_samples: RenderSamples
var _measured_viewport := RID()
var _sampler := PerfSampler.new()
var _ride: RouteRide
var _frame_trace := PackedStringArray()
var _experiment_flags: ExperimentFlags

@onready var _camera: OrbitCamera = $Camera
@onready var _label: Label = $Hud/FpsLabel
@onready var _generator: WorldGenerator = $WorldGenerator
@onready var _weather: WeatherController = get_node_or_null("Weather")
@onready var _director: AgentDirector = get_node_or_null("AgentDirector")


func _enter_tree() -> void:
	_started_at = Time.get_ticks_msec()
	_options = CliOptions.parse(OS.get_cmdline_user_args())
	_experiment_flags = ExperimentFlags.parse(_options)
	_apply_map_size()
	_apply_terrain_format()
	_apply_terrain_rings()
	VegetationView.configure($WorldGenerator, _experiment_flags)


func _ready() -> void:
	if _options.has("perf-detail") and _options.has("fps-report"):
		_render_samples = RenderSamples.new()
		_measured_viewport = get_viewport().get_viewport_rid()
		RenderingServer.viewport_set_measure_render_time(_measured_viewport, true)
		var streamer := _streamer()
		if streamer != null:
			streamer.measure = true
	_apply_face_cull()
	TerrainRingView.configure(_streamer(), _camera, _weather)
	_apply_spawn_budget()
	_fit_overworld()
	_apply_camera_options()
	_apply_route()
	_apply_time_of_day()
	_apply_season()
	_start_weather()
	_start_agents()
	if _options.has("screenshot"):
		_screenshot_when_ready.call_deferred()


func _exit_tree() -> void:
	if _measured_viewport.is_valid():
		RenderingServer.viewport_set_measure_render_time(_measured_viewport, false)


func _process(delta: float) -> void:
	var fps := Engine.get_frames_per_second()
	var triangles := Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)
	_label.text = "%d FPS · %.1f M triangles · %s" % [fps, triangles / 1_000_000.0, _world_size()]
	var streamer := _streamer()
	if streamer != null:
		_update_streamer(streamer, delta)
		_log_first_view(streamer)
	if _weather != null:
		_weather.follow(_camera.target)
	if _director != null:
		_director.set_focus(Vector2(_camera.target.x, _camera.target.z))
	if _options.has("fps-report"):
		_track_fps(delta, report_seconds(_options))


func _start_weather() -> void:
	if _weather == null:
		return
	_weather.set_weather_seed(_generator.params.world_seed)
	_weather.follow(_camera.target)
	var streamer := _streamer()
	if streamer != null:
		streamer.region_shown.connect(_weather.update_height_field)
	if _options.has("weather"):
		_weather.auto_change_seconds = 0.0
		_weather.set_weather(StringName(_options.weather), 0.0)


func _start_agents() -> void:
	if _director == null or _generator.last_plan == null:
		return
	var counts := agent_counts(_options, Vector2i(_director.sheep_count, _director.npc_count))
	_director.sheep_count = counts.x
	_director.npc_count = counts.y
	_director.start(_generator.last_plan, _generator.params)
	_generator.release_voxel_assets()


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
	var generator: WorldGenerator = $WorldGenerator
	if size > 0 and generator.params is OverworldParams:
		var params := generator.params.duplicate() as OverworldParams
		params.map_size = size
		generator.params = params


## --terrain-format=uv brings back the UV stream of streamed terrain for comparisons, color8 is the
## default; any other value is refused. The generator's parameters are copied first, so the shared
## resource stays untouched.
func _apply_terrain_format() -> void:
	if not _options.has("terrain-format"):
		return
	var format := String(_options["terrain-format"])
	var generator: WorldGenerator = $WorldGenerator
	if not ["color8", "uv"].has(format) or generator.params == null:
		Log.warn("ignoring --terrain-format=%s (color8 or uv)" % format, "WorldView")
		return
	var params := generator.params.duplicate() as WorldParams
	params.terrain_color8 = format == "color8"
	generator.params = params


## --terrain-rings=<0..5> selects the maximum detail-ring level. 0 keeps the regular streamer.
func _apply_terrain_rings() -> void:
	if not _options.has("terrain-rings"):
		return
	var value := String(_options["terrain-rings"])
	var generator: WorldGenerator = $WorldGenerator
	if not value.is_valid_int() or int(value) < 0 or int(value) > 5 or generator.params == null:
		Log.warn("ignoring --terrain-rings=%s (0 to 5)" % value, "WorldView")
		return
	var params := generator.params.duplicate() as WorldParams
	params.terrain_rings = int(value)
	generator.params = params


## --face-cull=count reports how many terrain rectangles face away from the camera; it needs
## --perf-detail, which turns the region metrics on.
func _apply_face_cull() -> void:
	if not _options.has("face-cull"):
		return
	var mode := StringName(String(_options["face-cull"]))
	var streamer := _streamer()
	if (
		mode != DirectionalTerrain.MODE_COUNT
		or streamer == null
		or not streamer.measure
		or streamer.rings != null
	):
		Log.warn("ignoring --face-cull=%s (count, with --perf-detail)" % mode, "WorldView")
		return
	streamer.face_cull = mode


## --spawn-us=<n> limits the time a frame spends spawning streamed regions; 0 keeps the cap alone.
func _apply_spawn_budget() -> void:
	var streamer := _streamer()
	if not _options.has("spawn-us") or streamer == null:
		return
	var value := String(_options["spawn-us"])
	if not value.is_valid_int() or int(value) < 0:
		Log.warn("ignoring --spawn-us=%s (a number of microseconds)" % value, "WorldView")
		return
	streamer.spawn_budget_us = int(value)


func _fit_overworld() -> void:
	var params := _generator.params as OverworldParams
	var camera := _camera as OverworldCamera
	if params == null or camera == null:
		return
	var size := params.map_size * params.voxel_size
	var lighting := get_node_or_null("Lighting")
	if lighting != null and lighting.has_method("fit_to_map"):
		lighting.call("fit_to_map", size, params.river_x)
	if int(String(_options.get("map-size", "0"))) > 0 and not _options.has("target"):
		camera.target = Vector3(size * 0.5, camera.target.y, size * 0.5)
	camera.fit_to_map(size)


func _update_streamer(streamer: WorldStreamer, delta: float) -> void:
	var focus := Vector2(_camera.target.x, _camera.target.z)
	streamer.focus = focus
	var camera := _camera as OverworldCamera
	if camera != null:
		streamer.visible_area = camera.ground_view_bounds()
		if _director != null:
			_director.set_view_bounds(streamer.visible_area)
		streamer.prefetch_area = _predict_view(streamer.visible_area, focus - _last_focus, delta)
	_last_focus = focus


func _predict_view(view: Rect2, step: Vector2, delta: float) -> Rect2:
	var speed := _camera.distance * OverworldCamera.SPEED_PER_DISTANCE
	if delta <= 0.0 or step.length() > speed * delta * 1.1 or step.is_zero_approx():
		return Rect2()
	var ahead := Rect2(view.position + step * (PREFETCH_SECONDS / delta), view.size)
	return view.merge(ahead)


func _log_first_view(streamer: WorldStreamer) -> void:
	var seconds := (Time.get_ticks_msec() - _started_at) / 1000.0
	if _first_visible_ms < 0 and streamer.pending_visible() == 0:
		_first_visible_ms = Time.get_ticks_msec() - _started_at
		Log.info("first full view in %.2f s" % seconds, "Streaming")
	if not _prefetch_logged and streamer.pending_in_view() == 0:
		_prefetch_logged = true
		Log.info("initial prefetch complete in %.2f s" % seconds, "Streaming")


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
	if _ride != null and _ride.is_reloading():
		_poll_reload()
		return
	if not (_ride != null and _ride.started) and not _view_complete():
		return
	if _elapsed == 0.0:
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	_elapsed += delta
	if _elapsed < FPS_WARMUP_SECONDS:
		return
	_drive_route(_elapsed - FPS_WARMUP_SECONDS)
	_trace_frame(delta)
	_sampler.add_frame(
		delta,
		int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)),
		int(Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME)),
		int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))
	)
	if _render_samples != null:
		_render_samples.add_render(
			RenderingServer.viewport_get_measured_render_time_cpu(_measured_viewport),
			RenderingServer.viewport_get_measured_render_time_gpu(_measured_viewport)
		)
	if _elapsed >= FPS_WARMUP_SECONDS + RouteRide.measure_seconds(_ride, duration):
		_finish_measurement(delta)


## --route puts the camera on the route's first stop (--route-time: at that second), input locked.
func _apply_route() -> void:
	var params := _generator.params as OverworldParams
	var camera := _camera as OverworldCamera
	if params == null or camera == null:
		return
	_ride = RouteRide.create(_options, params.map_size * params.voxel_size)
	if _ride == null:
		return
	Log.info(RouteRide.suffix(_ride).trim_prefix(" | "), "WorldView")
	camera.input_locked = true
	_ride.pose(camera, maxf(_ride.preview_seconds, 0.0))


## Every frame counts during the ride, whether or not the view is complete.
func _drive_route(seconds: float) -> void:
	if _ride == null or not _ride.is_riding():
		return
	_ride.started = true
	_ride.pose(_camera, seconds)


## A ride's reload clock starts at the final pose; the report is built once the view is complete.
func _finish_measurement(delta: float) -> void:
	if _ride == null:
		_report_and_quit()
		return
	_ride.begin_reload(Time.get_ticks_msec())
	var streamer := _streamer()
	if streamer != null:
		_update_streamer(streamer, delta)
	_poll_reload()


func _poll_reload() -> void:
	var streamer := _streamer()
	var pending := streamer.pending_visible() if streamer != null else 0
	if _ride.poll_reload(pending, Time.get_ticks_msec()):
		_report_and_quit()


func _report_and_quit() -> void:
	_save_frame_trace()
	var summary := _sampler.summary()
	Log.info(_report_line(summary), "Perf")
	if _render_samples != null:
		var detail := _detail_report(summary)
		if _ride != null:
			detail.reload_ms = _ride.reload_ms
		Log.info(JSON.stringify(detail), "PerfJSON")
	get_tree().quit()


## --frame-trace=<path> writes one CSV row per measured frame: its length, the regions spawned and
## the microseconds spent spawning in it (this node runs before the streamer, so these are the
## values of the frame `delta` measured), and the regions still missing in view and around it.
func _trace_frame(delta: float) -> void:
	var streamer := _streamer()
	if not _options.has("frame-trace") or streamer == null:
		return
	_frame_trace.append(
		(
			"%.3f,%d,%d,%d,%d"
			% [
				delta * 1000.0,
				streamer.last_spawned,
				streamer.last_spawn_us,
				streamer.pending_visible(),
				streamer.pending_in_view()
			]
		)
	)


func _save_frame_trace() -> void:
	if not _options.has("frame-trace"):
		return
	var file := FileAccess.open(String(_options["frame-trace"]), FileAccess.WRITE)
	if file == null:
		Log.warn(
			"cannot write the frame trace: %s" % error_string(FileAccess.get_open_error()), "Perf"
		)
		return
	file.store_line("frame_ms,spawned,spawn_us,missing_visible,pending")
	for row in _frame_trace:
		file.store_line(row)


func _report_line(summary: Dictionary) -> String:
	var video := Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / BYTES_PER_MEGABYTE
	var static_memory := Performance.get_monitor(Performance.MEMORY_STATIC) / BYTES_PER_MEGABYTE
	var simulation := _director.last_step_ms() if _director != null else 0.0
	var views := _director.last_view_sync_ms() if _director != null else 0.0
	return (
		"%s%s | %s | vram %d MB | static %d MB | sim %.2f ms | views %.2f ms"
		% [
			spot_name(_options),
			RouteRide.suffix(_ride),
			PerfSampler.format(summary),
			video,
			static_memory,
			simulation,
			views
		]
	)


func _detail_report(summary: Dictionary) -> Dictionary:
	var report := _render_samples.summary()
	report.merge(summary)
	report.merge(_run_metadata())
	report.draws = summary.avg_draw_calls
	report.primitives = summary.avg_primitives
	report.vram = int(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED))
	report.first_visible_ms = _first_visible_ms if _first_visible_ms >= 0 else null
	var streamer := _streamer()
	if streamer != null:
		var regions := RegionMetrics.summarize(streamer.take_metrics())
		regions.merge(streamer.region_counts())
		report.region_stats = regions
		if streamer.face_cull != &"":
			report.face_cull = streamer.face_cull_stats(get_viewport().get_camera_3d())
	else:
		report.region_stats = null
	return report


func _run_metadata() -> Dictionary:
	var size := get_viewport().get_texture().get_size()
	var metadata := {
		"schema": 1,
		"session_id": _options.get("session-id", str(OS.get_process_id())),
		"revision": _options.get("revision", null),
		"spot": spot_name(_options),
		"seed": _generator.params.world_seed,
		"backend": VoxelMesher.backend_id(),
		"resolution": [size.x, size.y],
		"map_size": _generator.params.world_size(),
		"weather": _weather.weather_name if _weather != null else null,
		"agents": _agent_metrics(),
		"variant": _options.get("variant", "default"),
		"target": [_camera.target.x, _camera.target.z],
		"distance": _camera.distance,
		"pitch": _camera.pitch_deg,
		"yaw": _camera.yaw_deg,
		"vram_unit": "bytes",
	}
	metadata.merge(RouteRide.metadata(_ride))
	return metadata


func _agent_metrics() -> Dictionary:
	if _director == null:
		return {}
	return {
		"sheep": _director.sheep_count,
		"villagers": _director.npc_count,
		"smoothed_tick_ms":
		{
			"simulation": _director.last_step_ms(),
			"views": _director.last_view_sync_ms(),
		},
	}
