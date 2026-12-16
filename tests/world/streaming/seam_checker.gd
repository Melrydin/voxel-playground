class_name SeamChecker
extends RefCounted
## Geometry checks for terrain seams, in metres with a small tolerance instead of rounding: edges of
## triangle meshes in a shared plane are clipped to an interval, cut at every vertex that lies on
## them and paired by orientation; corners are checked by the edge rays around their vertices in 3D.

const EPSILON := 0.00001


## Directed edges of the triangles that lie in the plane, as [Vector2(along, y), Vector2(along, y)].
## Edges of downward faces (the underside of a voxel slab, which no seam can close and nobody sees)
## come back in their own list so the caller can account for them.
static func plane_edges(arrays: Array, origin: Vector3, plane: float, along_z: bool) -> Dictionary:
	var result := {"surface": [], "underside": []}
	if arrays.is_empty():
		return result
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	for first in range(0, indices.size(), 3):
		var list: Array = result.underside if normals[indices[first]].y < -0.5 else result.surface
		for corner in 3:
			var from := vertices[indices[first + corner]] + origin
			var to := vertices[indices[first + (corner + 1) % 3]] + origin
			if absf(_across(from, along_z) - plane) < EPSILON * 10.0:
				if absf(_across(to, along_z) - plane) < EPSILON * 10.0:
					list.append([_along(from, along_z), _along(to, along_z)])
	return result


## Pieces that do not meet exactly one opposite twin and are not repeated, after clipping the edges
## to [low, high] and cutting them at every vertex lying on them. Vertical pieces on the interval
## ends belong to the sibling tile next door; `end_problems` accounts for them.
static func open_edges(edges: Array, low: float, high: float) -> Array:
	var counted := _count_pieces(edges, low, high, false)
	var open := []
	for key: Vector2i in counted.counts:
		var twin: int = counted.counts.get(Vector2i(key.y, key.x), 0)
		if counted.counts[key] != 1 or twin != 1:
			open.append(counted.ends[key])
	return open


static func count_open(edges: Array, low: float, high: float) -> int:
	return open_edges(edges, low, high).size()


## Vertical pieces on the interval ends that appear more than once or already have a twin; each
## must stand alone, as its twin belongs to the sibling tile that is not part of the pair.
static func end_problems(edges: Array, low: float, high: float) -> int:
	var counted := _count_pieces(edges, low, high, true)
	var problems := 0
	for key: Vector2i in counted.counts:
		if counted.counts[key] != 1 or counted.counts.has(Vector2i(key.y, key.x)):
			problems += 1
	return problems


## Total length of the edges inside [low, high].
static func length_within(edges: Array, low: float, high: float) -> float:
	var total := 0.0
	for edge: Array in edges:
		var piece := _clip(edge[0], edge[1], low, high)
		if not piece.is_empty():
			total += piece[0].distance_to(piece[1])
	return total


## For every vertex of the sources within the corner's column, the rays of the triangle edges that
## leave it and arrive at it in 3D: each ray must have exactly one of each. Returns the violations.
static func star_problems(sources: Array, corner_xz: Vector2) -> int:
	var stars := {}
	for source: Array in sources:
		_collect_star(source[0], source[1], corner_xz, stars)
	var problems := 0
	for star: Array in stars.values():
		problems += _star_violations(star[1], star[2])
	return problems if not stars.is_empty() else 1


## Largest height (metres) over which two faces facing `direction` share the plane at some point
## along it, sampled at `samples` positions inside [low, high].
static func max_overlap(
	arrays: Array, direction: Vector2i, plane: float, low: float, high: float, samples: int
) -> float:
	var along_z := direction.x != 0
	var triangles := _facing_triangles(arrays, direction, plane, along_z)
	var worst := 0.0
	for step in samples:
		var along := lerpf(low, high, (step + 0.37) / samples)
		var spans := []
		for triangle: Array in triangles:
			var span := _span_at(triangle, along)
			if not span.is_empty():
				spans.append(span)
		for first in spans.size():
			for second in range(first + 1, spans.size()):
				var top := minf(spans[first][1], spans[second][1])
				worst = maxf(worst, top - maxf(spans[first][0], spans[second][0]))
	return worst


static func _across(point: Vector3, along_z: bool) -> float:
	return point.x if along_z else point.z


static func _along(point: Vector3, along_z: bool) -> Vector2:
	return Vector2(point.z if along_z else point.x, point.y)


static func _clip(from: Vector2, to: Vector2, low: float, high: float, ends: bool = false) -> Array:
	if absf(from.x - to.x) < EPSILON:
		var at_end := absf(from.x - low) < EPSILON or absf(from.x - high) < EPSILON
		if at_end == ends and from.x > low - EPSILON and from.x < high + EPSILON:
			return [from, to]
		return []
	if ends:
		return []
	var start := clampf((low - from.x) / (to.x - from.x), 0.0, 1.0)
	var end := clampf((high - from.x) / (to.x - from.x), 0.0, 1.0)
	if start > end:
		var swap := start
		start = end
		end = swap
	if end - start < EPSILON:
		return []
	return [from.lerp(to, start), from.lerp(to, end)]


static func _cut(from: Vector2, to: Vector2, points: Array[Vector2]) -> Array[Vector2]:
	var direction := to - from
	var length := direction.length()
	var inner: Array[Vector2] = []
	for point in points:
		var offset := point - from
		var along := offset.dot(direction) / length
		if along > EPSILON and along < length - EPSILON:
			if absf(offset.cross(direction)) / length < EPSILON:
				inner.append(point)
	inner.sort_custom(
		func(a: Vector2, b: Vector2) -> bool:
			return (a - from).dot(direction) < (b - from).dot(direction)
	)
	var pieces: Array[Vector2] = [from]
	for point in inner:
		if pieces.back().distance_to(point) > EPSILON:
			pieces.append(point)
	pieces.append(to)
	return pieces


## One id for all points within EPSILON of each other.
static func _id(point: Vector2, ids: Dictionary) -> int:
	var cell := Vector2i((point / (EPSILON * 10.0)).round())
	for dx in range(-1, 2):
		for dy in range(-1, 2):
			var known: Variant = ids.get(cell + Vector2i(dx, dy))
			if known != null and known[0].distance_to(point) < EPSILON * 2.0:
				return known[1]
	ids[cell] = [point, ids.size()]
	return ids[cell][1]


static func _count_pieces(edges: Array, low: float, high: float, ends: bool) -> Dictionary:
	var clipped := []
	var points: Array[Vector2] = []
	for edge: Array in edges:
		var piece := _clip(edge[0], edge[1], low, high, ends)
		if not piece.is_empty():
			clipped.append(piece)
			points.append(piece[0])
			points.append(piece[1])
	var ids := {}
	var result := {"counts": {}, "ends": {}}
	for piece: Array in clipped:
		var cuts := _cut(piece[0], piece[1], points)
		for index in cuts.size() - 1:
			var key := Vector2i(_id(cuts[index], ids), _id(cuts[index + 1], ids))
			result.counts[key] = result.counts.get(key, 0) + 1
			result.ends[key] = [cuts[index], cuts[index + 1]]
	return result


static func _collect_star(
	arrays: Array, origin: Vector3, corner: Vector2, stars: Dictionary
) -> void:
	if arrays.is_empty():
		return
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	for first in range(0, indices.size(), 3):
		for corner_index in 3:
			var from := vertices[indices[first + corner_index]] + origin
			var to := vertices[indices[first + (corner_index + 1) % 3]] + origin
			_add_ray(from, to, corner, stars, true)
			_add_ray(to, from, corner, stars, false)


## Registers the edge as seen from `from` when that vertex stands in the corner column.
static func _add_ray(
	from: Vector3, to: Vector3, corner: Vector2, stars: Dictionary, leaving: bool
) -> void:
	if Vector2(from.x, from.z).distance_to(corner) > EPSILON * 10.0:
		return
	var key := Vector2i(0, roundi(from.y / (EPSILON * 10.0)))
	for shift in [-1, 0, 1]:
		if stars.has(key + Vector2i(0, shift)):
			key += Vector2i(0, shift)
			break
	if not stars.has(key):
		stars[key] = [from, [], []]
	var ray := (to - from).normalized()
	stars[key][1 if leaving else 2].append(ray)


static func _star_violations(leaving: Array, arriving: Array) -> int:
	var rays: Array[Vector3] = []
	for ray: Vector3 in leaving + arriving:
		var known := false
		for other in rays:
			known = known or other.dot(ray) > 1.0 - 0.000001
		if not known:
			rays.append(ray)
	var problems := 0
	for ray in rays:
		if _near(leaving, ray) != 1 or _near(arriving, ray) != 1:
			problems += 1
	return problems


static func _near(rays: Array, ray: Vector3) -> int:
	var count := 0
	for other: Vector3 in rays:
		if other.dot(ray) > 1.0 - 0.000001:
			count += 1
	return count


static func _facing_triangles(
	arrays: Array, direction: Vector2i, plane: float, along_z: bool
) -> Array:
	var result := []
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var facing := Vector3(direction.x, 0, direction.y)
	for first in range(0, indices.size(), 3):
		var corners := []
		for slot in 3:
			var index := indices[first + slot]
			if (
				normals[index] == facing
				and absf(_across(vertices[index], along_z) - plane) < EPSILON * 10.0
			):
				corners.append(_along(vertices[index], along_z))
		if corners.size() == 3:
			result.append(corners)
	return result


static func _span_at(triangle: Array, along: float) -> Array:
	var heights: Array[float] = []
	for edge in 3:
		var from: Vector2 = triangle[edge]
		var to: Vector2 = triangle[(edge + 1) % 3]
		if (from.x - along) * (to.x - along) < 0.0:
			heights.append(lerpf(from.y, to.y, (along - from.x) / (to.x - from.x)))
	if heights.size() < 2:
		return []
	return [minf(heights[0], heights[1]), maxf(heights[0], heights[1])]
