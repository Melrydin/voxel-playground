@tool
class_name DirectionalTerrain
extends RefCounted
## The camera-facing side of the face-direction trial: which of a region's six face directions the
## main camera can see (FaceVisibility), and what skipping the others would save and cost. Lights and
## the height field see the terrain from elsewhere and always get every direction.

const MODE_COUNT := &"count"
const MODE_SPLIT := &"split"
const DIRECTIONS := 6


static func is_valid_mode(mode: StringName) -> bool:
	return mode == MODE_COUNT or mode == MODE_SPLIT


## The directions the camera can see on this terrain mesh; every direction without a camera or a mesh.
static func main_mask(camera: Camera3D, terrain: MeshInstance3D) -> int:
	if camera == null or terrain == null or terrain.mesh == null or not terrain.is_inside_tree():
		return FaceVisibility.ALL
	var eye := terrain.global_transform.affine_inverse() * camera.global_position
	return FaceVisibility.mask(terrain.mesh.get_aabb(), eye)


static func shadow_mask() -> int:
	return FaceVisibility.ALL


## What a mask does to one region's opaque surface. `counts` holds the rectangles per direction.
## Skipping directions needs one surface call per direction left, where there is one today.
static func rejection(counts: Array, mask: int) -> Dictionary:
	var culled := 0
	var kept := 0
	for direction in DIRECTIONS:
		if mask & (1 << direction) == 0:
			culled += counts[direction]
		elif counts[direction] > 0:
			kept += 1
	return {"culled": culled, "extra_draws": maxi(kept - 1, 0)}
