class_name PerfEndpoint
extends RefCounted
## What a perf report says about the sampled frames, read in the frame sampling stops. A camera
## ride keeps the streamer running afterwards (the reload), and that must not leak into the report.


static func capture(summary: Dictionary, line: String, streamer: WorldStreamer) -> Dictionary:
	return {
		"summary": summary,
		"line": line,
		"vram": int(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED)),
		"records": streamer.take_metrics() if streamer != null else [],
		"counts": streamer.region_counts() if streamer != null else {},
	}
