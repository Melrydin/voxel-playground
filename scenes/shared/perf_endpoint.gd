class_name PerfEndpoint
extends RefCounted
## The live values a perf report needs, read when frame sampling stops. A camera ride keeps the
## streamer running afterwards (the reload), and that must not leak into the report. Only cheap
## reads belong here: the reload clock is running while this is captured.


static func capture(
	streamer: WorldStreamer, director: AgentDirector, camera: Camera3D = null
) -> Dictionary:
	return {
		"vram": int(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED)),
		"static": int(Performance.get_monitor(Performance.MEMORY_STATIC)),
		"sim": director.last_step_ms() if director != null else 0.0,
		"views": director.last_view_sync_ms() if director != null else 0.0,
		"records": streamer.take_metrics() if streamer != null else [],
		"counts": streamer.region_counts() if streamer != null else {},
		"face_counts":
		streamer.face_cull_stats(camera) if streamer != null and streamer.face_cull != &"" else {},
	}
