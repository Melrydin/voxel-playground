class_name RouteRide
extends RefCounted
## One --route run of the world view: which route, its stops in time, whether it only poses the
## camera for a screenshot (--route-time) and the reload timer that runs after the ride stops.

const RELOAD_TIMEOUT_SECONDS := 30.0

var route: StringName
var size_m: float
var times: Array[float]
## Seconds on the ride to hold the camera at for a screenshot; negative for a real ride.
var preview_seconds := -1.0
var started := false
## Milliseconds from the end of the ride until no visible region is pending; -1 if never.
var reload_ms := -1
var _reload_started_msec := -1


## Null without a valid --route. Invalid values and an unusable --route-time are warned about.
static func create(options: Dictionary, map_size_m: float) -> RouteRide:
	var route_name := StringName(String(options.get("route", "")))
	if not BenchmarkRoute.is_valid_route(route_name):
		if options.has("route"):
			VoxelLog.warn("ignoring --route=%s (stream, bounded)" % options["route"], "WorldView")
		if options.has("route-time"):
			VoxelLog.warn(
				"ignoring --route-time=%s without a valid --route" % options["route-time"],
				"WorldView"
			)
		return null
	var ride := RouteRide.new()
	ride.route = route_name
	ride.size_m = map_size_m
	ride.times = ride._stops()
	ride._read_preview(options)
	return ride


## " | route=<label>" for the perf line, plus the reload once it ran; empty without a route.
static func suffix(ride: RouteRide) -> String:
	if ride == null:
		return ""
	return " | route=%s, %.0f s" % [ride.label(), ride.duration()]


## " | reload <ms> ms" once the reload settled or timed out; empty without a ride.
static func reload_text(ride: RouteRide) -> String:
	return "" if ride == null else " | reload %d ms" % ride.reload_ms


## Report fields: a plain "static" for runs without an accepted route, no route fields.
static func metadata(ride: RouteRide) -> Dictionary:
	if ride == null:
		return {"route": "static"}
	return {"route": ride.route, "route_stress": ride.is_stress(), "route_seconds": ride.duration()}


## How long to sample: an accepted ride lasts its schedule, whatever --fps-report asks; static runs
## sample for --fps-report.
static func measure_seconds(ride: RouteRide, report_seconds: float) -> float:
	return report_seconds if ride == null else ride.duration()


func duration() -> float:
	return times[-1]


func is_stress() -> bool:
	return route == BenchmarkRoute.STREAM and BenchmarkRoute.is_stress(size_m)


func label() -> String:
	if is_stress():
		return "%s (stress: scaled to map)" % route
	if route == BenchmarkRoute.BOUNDED:
		return "%s (%d m/s)" % [route, int(BenchmarkRoute.BOUNDED_SPEED)]
	return String(route)


func pose(camera: OrbitCamera, seconds: float) -> void:
	var focus := BenchmarkRoute.focus_at(seconds, size_m, times)
	camera.target = Vector3(focus.x, camera.target.y, focus.y)
	camera.yaw_deg = BenchmarkRoute.yaw_at(seconds, times)
	camera.pitch_deg = BenchmarkRoute.pitch_at(seconds, times)
	camera.set_distance(BenchmarkRoute.distance_at(seconds, times))


## Every frame counts during the ride, whether or not the view is complete.
func drive(camera: OrbitCamera, seconds: float) -> void:
	if is_riding():
		started = true
		pose(camera, seconds)


func is_riding() -> bool:
	return preview_seconds < 0.0


func begin_reload(now_msec: int) -> void:
	_reload_started_msec = now_msec


func is_reloading() -> bool:
	return _reload_started_msec >= 0


## True once the reload has settled or timed out, with `reload_ms` set (-1 on timeout).
func poll_reload(pending_visible: int, now_msec: int) -> bool:
	var waited := now_msec - _reload_started_msec
	if pending_visible == 0:
		reload_ms = waited
		return true
	return waited >= int(RELOAD_TIMEOUT_SECONDS * 1000.0)


func _stops() -> Array[float]:
	if route == BenchmarkRoute.BOUNDED:
		return BenchmarkRoute.times_for(size_m, BenchmarkRoute.BOUNDED_SPEED)
	return BenchmarkRoute.TIMES


func _read_preview(options: Dictionary) -> void:
	if not options.has("route-time"):
		return
	var seconds := BenchmarkRoute.parse_time(String(options["route-time"]), duration())
	if seconds < 0.0 or options.has("fps-report") or not options.has("screenshot"):
		VoxelLog.warn(
			(
				"ignoring --route-time=%s (0..%.0f s, needs --screenshot, not with --fps-report)"
				% [options["route-time"], duration()]
			),
			"WorldView"
		)
		return
	preview_seconds = seconds
