@tool
class_name TileTransition
extends RefCounted
## The incoming meshes and seam changes that must become visible together.

var generation: int
var outgoing: Array[Vector3i] = []
var leaving: Array[Vector3i] = []
var plans: Dictionary[Vector3i, TerrainSeam.Plan] = {}
var _available: Dictionary[Vector3i, bool] = {}


static func ready(required: int, available: int, generation: int, current: int) -> bool:
	return (available & required) == required and generation == current


static func required_children(parent: Vector3i, map_voxels: int) -> int:
	if parent.y <= 0:
		return 0
	var mask := 0
	var edge := TerrainRings.BASE_TILE_VOXELS << (parent.y - 1)
	var limit := ceili(float(map_voxels) / edge)
	var bounds := Rect2i(0, 0, limit, limit)
	for index in 4:
		var child := child_at(parent, index)
		if bounds.has_point(Vector2i(child.x, child.z)):
			mask |= 1 << index
	return mask


static func child_at(parent: Vector3i, index: int) -> Vector3i:
	return Vector3i(parent.x * 2 + (index & 1), parent.y - 1, parent.z * 2 + (index >> 1))


func accept(key: Vector3i, stamp: int, current: int) -> bool:
	if stamp != generation or not ready(0, 0, stamp, current):
		return false
	if not plans.has(key) or _available.has(key):
		return false
	_available[key] = true
	return true


func is_complete(current: int, map_voxels: int) -> bool:
	if generation != current or _available.size() != plans.size():
		return false
	var previous := {}
	for key in outgoing:
		previous[key] = true
	# A refining parent needs full child coverage. On coarsening the incoming parent
	# already supplies that entire area, including any children the old view had yet to load.
	return _complete_children(previous, _available, map_voxels, current)


func _complete_children(
	parents: Dictionary, children: Dictionary, map_voxels: int, current: int
) -> bool:
	for key: Vector3i in parents:
		if key.y == 0 or children.has(key) or not _has_descendant(key, children):
			continue
		var required := required_children(key, map_voxels)
		var present := _available_children(key, children, map_voxels)
		if not ready(required, present, generation, current):
			return false
	return true


static func _has_descendant(key: Vector3i, children: Dictionary) -> bool:
	for child: Vector3i in children:
		var steps := key.y - child.y
		if steps > 0 and (child.x >> steps) == key.x and (child.z >> steps) == key.z:
			return true
	return false


static func _available_children(parent: Vector3i, children: Dictionary, map_voxels: int) -> int:
	var mask := 0
	var required := required_children(parent, map_voxels)
	for index in 4:
		if (
			(required & (1 << index)) != 0
			and _is_covered(child_at(parent, index), children, map_voxels)
		):
			mask |= 1 << index
	return mask


static func _is_covered(key: Vector3i, children: Dictionary, map_voxels: int) -> bool:
	if children.has(key):
		return true
	return (
		key.y > 0
		and ready(
			required_children(key, map_voxels), _available_children(key, children, map_voxels), 0, 0
		)
	)
