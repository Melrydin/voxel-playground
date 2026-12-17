class_name PerfReport
extends RefCounted
## Text line, JSON detail and frame trace of a finished perf run. Everything is passed in, so the
## values come from the endpoint snapshot and not from the live scene after a ride's reload.

const BYTES_PER_MEGABYTE := 1_048_576.0


## `label` is the spot name plus the route suffix.
static func line(label: String, summary: Dictionary, endpoint: Dictionary) -> String:
	var video: float = endpoint.vram / BYTES_PER_MEGABYTE
	var static_memory: float = endpoint.static / BYTES_PER_MEGABYTE
	var text := (
		"%s | %s | vram %d MB | static %d MB | sim %.2f ms | views %.2f ms"
		% [label, PerfSampler.format(summary), video, static_memory, endpoint.sim, endpoint.views]
	)
	var faces: Dictionary = endpoint.face_counts
	if not faces.is_empty():
		text += (
			" | face cull %d/%d rects across %d regions, %d extra draws"
			% [faces.culled, faces.rects, faces.regions, faces.extra_draws]
		)
	return text


## Adds the endpoint's memory and streaming figures to `report` (render samples, summary and
## metadata merged by the caller). `face_cull` stays out when empty.
static func finish(report: Dictionary, endpoint: Dictionary, first_visible_ms: int) -> Dictionary:
	report.draws = report.avg_draw_calls
	report.primitives = report.avg_primitives
	report.vram = endpoint.vram
	report.first_visible_ms = first_visible_ms if first_visible_ms >= 0 else null
	if endpoint.counts.is_empty():
		report.region_stats = null
		return report
	var regions := RegionMetrics.summarize(endpoint.records)
	regions.merge(endpoint.counts)
	report.region_stats = regions
	if not endpoint.face_counts.is_empty():
		report.face_cull = endpoint.face_counts
	return report


static func run_metadata(
	options: Dictionary,
	params: WorldParams,
	viewport_size: Vector2i,
	weather_name: Variant,
	camera: OrbitCamera,
	agents: Dictionary
) -> Dictionary:
	return {
		"schema": 1,
		"session_id": options.get("session-id", str(OS.get_process_id())),
		"revision": options.get("revision", null),
		"spot": String(options.get("spot", "default")),
		"seed": params.world_seed,
		"backend": VoxelMesher.backend_id(),
		"padding": String(VoxelMesher.effective_padding(params.native_padding)),
		"resolution": [viewport_size.x, viewport_size.y],
		"map_size": params.world_size(),
		"weather": weather_name,
		"agents": agents,
		"variant": options.get("variant", "default"),
		"target": [camera.target.x, camera.target.z],
		"distance": camera.distance,
		"pitch": camera.pitch_deg,
		"yaw": camera.yaw_deg,
		"vram_unit": "bytes",
	}


static func agent_metrics(director: AgentDirector, endpoint: Dictionary) -> Dictionary:
	if director == null:
		return {}
	return {
		"sheep": director.sheep_count,
		"villagers": director.npc_count,
		"smoothed_tick_ms": {"simulation": endpoint.sim, "views": endpoint.views},
	}


## --frame-trace=<path> writes one CSV row per measured frame, see WorldView._trace_frame.
static func save_frame_trace(path: String, rows: PackedStringArray) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		Log.warn(
			"cannot write the frame trace: %s" % error_string(FileAccess.get_open_error()), "Perf"
		)
		return
	file.store_line("frame_ms,spawned,spawn_us,missing_visible,pending")
	for row in rows:
		file.store_line(row)
