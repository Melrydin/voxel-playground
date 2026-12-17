class_name TerrainRingView
extends RefCounted


static func configure(
	streamer: WorldStreamer, camera: Camera3D, weather: WeatherController
) -> void:
	if streamer == null or streamer.rings == null:
		return
	camera.cull_mask &= ~TerrainRingStream.COLLISION_LAYER
	if weather != null:
		streamer.height_field = (
			weather.get_node("HeightField") as GPUParticlesCollisionHeightField3D
		)
		streamer.height_field.heightfield_mask |= TerrainRingStream.COLLISION_LAYER
		# The coarse ring tiles on the visual layer must never reach the weather heightfield.
		streamer.height_field.heightfield_mask &= ~TerrainRingStream.VISUAL_LAYER
