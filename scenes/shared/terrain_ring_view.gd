class_name TerrainRingView
extends RefCounted


static func configure(
	streamer: WorldStreamer, camera: Camera3D, weather: WeatherController, flags: ExperimentFlags
) -> void:
	if streamer == null or streamer.rings == null:
		return
	streamer.rings.lower = flags.seam_mode == ExperimentFlags.SEAM_LOWER
	camera.cull_mask &= ~TerrainRingStream.COLLISION_LAYER
	if weather != null:
		streamer.height_field = (
			weather.get_node("HeightField") as GPUParticlesCollisionHeightField3D
		)
		streamer.height_field.heightfield_mask |= TerrainRingStream.COLLISION_LAYER
