@tool
class_name FaceVisibility
extends RefCounted
## Which of the six axis-aligned face directions of a mesh can face a camera. A direction goes only
## when its faces face away for every point of the mesh's bounding box, so the mask never hides a
## face that could be seen. Bits 0 to 5 are +X, -X, +Y, -Y, +Z, -Z, the order of VoxelMesher.FACES.

const ALL := 63


## `bounds` and `eye` share one space, the mesh's own; `margin` keeps faces on the boundary.
static func mask(bounds: AABB, eye: Vector3, margin: float = 0.001) -> int:
	if not _is_usable(bounds, eye):
		return ALL
	var visible := ALL
	var end := bounds.end
	for axis in 3:
		if eye[axis] > end[axis] + margin:
			visible &= ~(1 << (axis * 2 + 1))
		elif eye[axis] < bounds.position[axis] - margin:
			visible &= ~(1 << (axis * 2))
	return visible


static func _is_usable(bounds: AABB, eye: Vector3) -> bool:
	if bounds.size.x < 0.0 or bounds.size.y < 0.0 or bounds.size.z < 0.0:
		return false
	return eye.is_finite() and bounds.position.is_finite() and bounds.size.is_finite()
