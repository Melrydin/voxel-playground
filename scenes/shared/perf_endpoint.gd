class_name PerfEndpoint
extends RefCounted
## The live values a perf report needs, read when frame sampling stops. A camera ride keeps the
## streamer running afterwards to measure reload time. Opt-in face counts walk the visible
## regions before the camera moves, so they describe the same frame as the other values.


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
