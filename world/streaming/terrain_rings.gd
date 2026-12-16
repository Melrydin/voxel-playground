@tool
class_name TerrainRings
extends RefCounted
## Plans disjoint terrain detail tiles in quadtree rings around the camera focus. A tile is the
## key Vector3i(tile_x, level, tile_z) on a grid anchored at the world origin; its edge is
## BASE_TILE_VOXELS << level fine voxels and every level uses the same sample grid, so each level
## covers twice the width at half the resolution. Focus, areas and map size are in fine voxels.

const BASE_TILE_VOXELS := 256
const VOXEL_SIZE_M := 0.05
## Metres within which the finest level is kept; each coarser ring doubles it.
const FIRST_RING_M := 25.0


## The level a point at this distance (metres) from the focus is built at, at most `last`.
static func level_for(distance_m: float, last: int) -> int:
	for level in last:
		if distance_m < FIRST_RING_M * (1 << level):
			return level
	return last


## Disjoint tiles covering every base tile that overlaps `area` (clipped to the map), finest around
## `focus`, with neighbouring tiles at most one level apart.
static func tiles(
	focus: Vector2,
	area: Rect2,
	map_voxels: int,
	last: int,
	voxel_size: float = VOXEL_SIZE_M,
	previous_splits: Dictionary = {}
) -> Array[Vector3i]:
	var clipped := area.intersection(Rect2(0, 0, map_voxels, map_voxels))
	var result: Array[Vector3i] = []
	if not clipped.has_area() or last < 0:
		return result
	var leaves := {}
	var request := {
		"focus": focus, "area": clipped, "voxel_size": voxel_size, "splits": previous_splits
	}
	var top_edge := BASE_TILE_VOXELS << last
	for tile_z in range(floori(clipped.position.y / top_edge), ceili(clipped.end.y / top_edge)):
		for tile_x in range(floori(clipped.position.x / top_edge), ceili(clipped.end.x / top_edge)):
			_subdivide(Vector3i(tile_x, last, tile_z), request, leaves)
	_balance(leaves, clipped)
	result.assign(leaves.keys())
	result.sort_custom(_sort_tiles)
	return result


## Tiles per level, indexed 0..last.
static func tiles_per_level(tiles_in: Array[Vector3i], last: int) -> Array[int]:
	var counts: Array[int] = []
	counts.resize(last + 1)
	counts.fill(0)
	for tile in tiles_in:
		counts[tile.y] += 1
	return counts


## Base tiles (256 voxel squares) covered per level, indexed 0..last.
static func cells_per_level(tiles_in: Array[Vector3i], last: int) -> Array[int]:
	var counts := tiles_per_level(tiles_in, last)
	for level in counts.size():
		counts[level] *= 1 << (2 * level)
	return counts


static func _subdivide(tile: Vector3i, request: Dictionary, leaves: Dictionary) -> void:
	var rect := _tile_rect(tile)
	if not rect.intersects(request.area):
		return
	if tile.y > 0 and _should_split(tile, rect, request):
		_split(tile, func(child: Vector3i) -> void: _subdivide(child, request, leaves))
	else:
		leaves[tile] = true


static func _should_split(tile: Vector3i, rect: Rect2, request: Dictionary) -> bool:
	var focus: Vector2 = request.focus
	var voxel_size: float = request.voxel_size
	var distance := focus.distance_to(focus.clamp(rect.position, rect.end)) * voxel_size
	var limit := FIRST_RING_M * (1 << (tile.y - 1))
	if request.splits.has(tile):
		limit += rect.size.x * voxel_size * 0.25
	return distance < limit


static func _split(tile: Vector3i, visit: Callable) -> void:
	for offset_z in 2:
		for offset_x in 2:
			visit.call(Vector3i(tile.x * 2 + offset_x, tile.y - 1, tile.z * 2 + offset_z))


## Splits tiles that touch a tile more than one level finer until no such pair is left.
static func _balance(leaves: Dictionary, clipped: Rect2) -> void:
	var changed := true
	while changed:
		changed = false
		for tile: Vector3i in leaves.keys():
			if tile.y >= 2 and _has_much_finer_neighbour(tile, leaves):
				leaves.erase(tile)
				_split(
					tile,
					func(child: Vector3i) -> void:
						if _tile_rect(child).intersects(clipped):
							leaves[child] = true
				)
				changed = true


static func _has_much_finer_neighbour(tile: Vector3i, leaves: Dictionary) -> bool:
	var rect := _tile_rect(tile)
	var probes := 1 << tile.y
	for index in probes:
		var along := (index + 0.5) * BASE_TILE_VOXELS
		var points := [
			Vector2(rect.position.x - 1, rect.position.y + along),
			Vector2(rect.end.x + 1, rect.position.y + along),
			Vector2(rect.position.x + along, rect.position.y - 1),
			Vector2(rect.position.x + along, rect.end.y + 1),
		]
		for point: Vector2 in points:
			var level := _level_at(point, tile.y, leaves)
			if level >= 0 and level < tile.y - 1:
				return true
	return false


## The level of the leaf covering the point, or -1 if none (outside the area or the map).
static func _level_at(point: Vector2, below: int, leaves: Dictionary) -> int:
	for level in below:
		var edge := float(BASE_TILE_VOXELS << level)
		if leaves.has(Vector3i(floori(point.x / edge), level, floori(point.y / edge))):
			return level
	return -1


static func _tile_rect(tile: Vector3i) -> Rect2:
	var edge := float(BASE_TILE_VOXELS << tile.y)
	return Rect2(tile.x * edge, tile.z * edge, edge, edge)


static func _sort_tiles(first: Vector3i, second: Vector3i) -> bool:
	if first.y != second.y:
		return first.y < second.y
	if first.z != second.z:
		return first.z < second.z
	return first.x < second.x
