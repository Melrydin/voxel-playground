@tool
class_name TerrainRingPlan
extends RefCounted
## A worker plans complete clipped roots, then groups changes whose intermediate edges would
## disagree. One group can publish while independent groups are still building.

const BASE := TerrainRings.BASE_TILE_VOXELS
const SIDES := [Vector2i.RIGHT, Vector2i.DOWN]

var generation: int
var params: OverworldParams
var focus: Vector2
var area: Rect2
var lower := false
var previous: Dictionary[Vector3i, TerrainSeam.Plan]
var groups: Array[TileTransition] = []
var planning_us := 0


func run() -> void:
	var started := Time.get_ticks_usec()
	var scale := 1.0 / params.voxel_size
	var splits := _split_ancestors(previous, params.terrain_rings)
	var footprint := _whole_roots(Rect2(area.position * scale, area.size * scale))
	var arrangement := TerrainRings.tiles(
		focus * scale, footprint, params.map_size, params.terrain_rings, params.voxel_size, splits
	)
	var leaves := {}
	var next: Dictionary[Vector3i, TerrainSeam.Plan] = {}
	for key in arrangement:
		leaves[key] = true
	for key in arrangement:
		next[key] = TerrainSeam.plan_from_leaves(key, leaves, lower)
	groups = group_changes(previous, next, params.map_size)
	for group in groups:
		group.generation = generation
	planning_us = Time.get_ticks_usec() - started


func _whole_roots(voxels: Rect2) -> Rect2:
	var edge := float(BASE << params.terrain_rings)
	var start := (voxels.position / edge).floor() * edge
	var end := (voxels.end / edge).ceil() * edge
	return Rect2(start, end - start)


static func _split_ancestors(leaves: Dictionary, last: int) -> Dictionary:
	var splits := {}
	for key: Vector3i in leaves:
		for level in range(key.y + 1, last + 1):
			var shift := level - key.y
			splits[Vector3i(key.x >> shift, level, key.z >> shift)] = true
	return splits


static func group_changes(
	previous_plans: Dictionary, next_plans: Dictionary, map_voxels: int
) -> Array[TileTransition]:
	var old := owners_of(previous_plans, map_voxels)
	var next := owners_of(next_plans, map_voxels)
	var changed := _changed_tiles(previous_plans, next_plans)
	var links := {}
	for key: Vector3i in changed:
		links[key] = key
	var cells := old.duplicate()
	cells.merge(next)
	for cell: Vector2i in cells:
		var before: Vector3i = old.get(cell, Vector3i(-1, -1, -1))
		var after: Vector3i = next.get(cell, Vector3i(-1, -1, -1))
		_link(links, before, after)
		for side: Vector2i in SIDES:
			_link_edges(links, before, after, old, next, cell + side)
	return _gather_groups(links, previous_plans, next_plans, next)


static func owners_of(plans: Dictionary, map_voxels: int) -> Dictionary[Vector2i, Vector3i]:
	var owners: Dictionary[Vector2i, Vector3i] = {}
	var limit := ceili(float(map_voxels) / BASE)
	for key: Vector3i in plans:
		var edge := 1 << key.y
		var start := Vector2i(key.x, key.z) * edge
		for z in range(start.y, mini(limit, start.y + edge)):
			for x in range(start.x, mini(limit, start.x + edge)):
				owners[Vector2i(x, z)] = key
	return owners


static func _changed_tiles(previous_plans: Dictionary, next_plans: Dictionary) -> Dictionary:
	var candidates := previous_plans.duplicate()
	candidates.merge(next_plans)
	for key: Vector3i in candidates.keys():
		var before: TerrainSeam.Plan = previous_plans.get(key)
		var after: TerrainSeam.Plan = next_plans.get(key)
		if _same_seam(before, after):
			candidates.erase(key)
	return candidates


static func _same_seam(before: TerrainSeam.Plan, after: TerrainSeam.Plan) -> bool:
	return (
		before != null
		and after != null
		and before.coarser == after.coarser
		and before.finer == after.finer
		and (before.lower == after.lower or after.coarser.is_empty())
	)


static func _link_edges(
	links: Dictionary,
	before: Vector3i,
	after: Vector3i,
	old: Dictionary,
	next: Dictionary,
	neighbour: Vector2i
) -> void:
	var old_side: Vector3i = old.get(neighbour, Vector3i(-1, -1, -1))
	var new_side: Vector3i = next.get(neighbour, Vector3i(-1, -1, -1))
	for left: Vector3i in [before, after]:
		for right: Vector3i in [old_side, new_side]:
			if left.y != right.y and left.y >= 0 and right.y >= 0:
				_link(links, left, right)


static func _link(links: Dictionary, first: Vector3i, second: Vector3i) -> void:
	if links.has(first) and links.has(second):
		links[_root_of(links, first)] = _root_of(links, second)


static func _root_of(links: Dictionary, key: Vector3i) -> Vector3i:
	while links[key] != key:
		links[key] = links[links[key]]
		key = links[key]
	return key


static func _gather_groups(
	links: Dictionary, previous_plans: Dictionary, next_plans: Dictionary, next: Dictionary
) -> Array[TileTransition]:
	var by_root := {}
	for key: Vector3i in links:
		var root := _root_of(links, key)
		if not by_root.has(root):
			by_root[root] = TileTransition.new()
		var group: TileTransition = by_root[root]
		if previous_plans.has(key):
			group.outgoing.append(key)
			var first_cell := Vector2i(key.x, key.z) * (1 << key.y)
			if not next.has(first_cell):
				group.leaving.append(key)
		if next_plans.has(key):
			group.plans[key] = next_plans[key]
	var result: Array[TileTransition] = []
	result.assign(by_root.values())
	return result
