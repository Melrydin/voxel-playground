class_name PerfRun
extends RefCounted
## The lifecycle of one --fps-report run: warm-up, measured frames (a camera ride moves the camera
## meanwhile), the endpoint snapshot, a ride's reload clock and the final reports. The view reads
## the scene into a `frame` dictionary each tick, so this class never touches nodes.
##
## frame: camera (OrbitCamera), now_msec, view_complete (true once a ride has started, whatever the
## streamer says), draw_calls, objects, primitives; render_cpu and render_gpu when `detailed`;
## pending_visible while reloading; streamer_trace [spawned, spawn_us, missing_visible, pending]
## when `traces()`.
##
## The view's order at the end of the run is: step returns ENDPOINT -> end pose is set (the ride's
## clock has started) -> streamer refresh -> endpoint snapshot -> finish.

enum Status { CONTINUE, ENDPOINT, DONE }

const WARMUP_SECONDS := 3.0

## Render timings go into the JSON report (--perf-detail).
var detailed := false
var first_visible_ms := -1
var _options: Dictionary
var _duration: float
var _ride: RouteRide
var _elapsed := 0.0
var _sampler := PerfSampler.new()
var _render_samples: RenderSamples
var _frame_trace := PackedStringArray()
var _endpoint := {}


## `duration` is the --fps-report length for static runs; a ride lasts its own schedule.
func _init(options: Dictionary, duration: float, ride: RouteRide = null) -> void:
	_options = options
	_duration = duration
	_ride = ride
	detailed = options.has("perf-detail") and options.has("fps-report")
	if detailed:
		_render_samples = RenderSamples.new()


func ride_started() -> bool:
	return _ride != null and _ride.started


func is_reloading() -> bool:
	return _ride != null and _ride.is_reloading()


func traces() -> bool:
	return _options.has("frame-trace")


func step(delta: float, frame: Dictionary) -> Status:
	if is_reloading():
		return _poll_reload(frame.pending_visible, frame.now_msec)
	if not frame.view_complete:
		return Status.CONTINUE
	if _elapsed == 0.0:
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	_elapsed += delta
	if _elapsed < WARMUP_SECONDS:
		return Status.CONTINUE
	if _ride != null:
		_ride.drive(frame.camera, _elapsed - WARMUP_SECONDS)
	_record_frame(delta, frame)
	if _elapsed < WARMUP_SECONDS + RouteRide.measure_seconds(_ride, _duration):
		return Status.CONTINUE
	if _ride != null:
		_ride.begin_reload(frame.now_msec)
	return Status.ENDPOINT


## Takes the snapshot the view made after the end pose; DONE for static runs, else the first
## poll of the reload clock.
func finish(endpoint: Dictionary, pending_visible: int, now_msec: int) -> Status:
	_endpoint = endpoint
	if _ride == null:
		return Status.DONE
	return _poll_reload(pending_visible, now_msec)


## `context`: params, viewport_size, weather_name, camera, director. `json` is empty unless
## `detailed`.
func reports(context: Dictionary) -> Dictionary:
	var summary := _sampler.summary()
	var label := String(_options.get("spot", "default")) + RouteRide.suffix(_ride)
	var text := PerfReport.line(label, summary, _endpoint) + RouteRide.reload_text(_ride)
	return {"text": text, "json": _json_report(summary, context)}


func write_trace() -> void:
	if traces():
		PerfReport.save_frame_trace(String(_options["frame-trace"]), _frame_trace)


func _poll_reload(pending_visible: int, now_msec: int) -> Status:
	return Status.DONE if _ride.poll_reload(pending_visible, now_msec) else Status.CONTINUE


func _record_frame(delta: float, frame: Dictionary) -> void:
	if traces() and frame.has("streamer_trace"):
		_frame_trace.append(_trace_row(delta, frame.streamer_trace))
	_sampler.add_frame(delta, frame.draw_calls, frame.objects, frame.primitives)
	if detailed:
		_render_samples.add_render(frame.render_cpu, frame.render_gpu)


## One CSV row per measured frame: its length and the streamer's values of the previous frame
## (the view runs before the streamer).
func _trace_row(delta: float, values: Array) -> String:
	return "%.3f,%d,%d,%d,%d" % [delta * 1000.0, values[0], values[1], values[2], values[3]]


func _json_report(summary: Dictionary, context: Dictionary) -> String:
	if not detailed:
		return ""
	var metadata := PerfReport.run_metadata(
		_options,
		context.params,
		context.viewport_size,
		context.weather_name,
		context.camera,
		PerfReport.agent_metrics(context.director, _endpoint)
	)
	metadata.merge(RouteRide.metadata(_ride))
	var report := _render_samples.summary()
	report.merge(summary)
	report.merge(metadata)
	var detail := PerfReport.finish(report, _endpoint, first_visible_ms)
	if _ride != null:
		detail.reload_ms = _ride.reload_ms
	return JSON.stringify(detail)
