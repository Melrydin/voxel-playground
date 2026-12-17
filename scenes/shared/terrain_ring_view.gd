class_name TerrainRingView
extends RefCounted


static func configure(
	streamer: WorldStreamer, camera: Camera3D, height_field: GPUParticlesCollisionHeightField3D
) -> void:
	if streamer == null or streamer.rings == null:
		return
	camera.cull_mask &= ~TerrainRingStream.COLLISION_LAYER
	if height_field != null:
		streamer.height_field = height_field
		height_field.heightfield_mask |= TerrainRingStream.COLLISION_LAYER
		# The coarse ring tiles on the visual layer must never reach the weather heightfield.
		height_field.heightfield_mask &= ~TerrainRingStream.VISUAL_LAYER
