class_name SeamChecker
extends RefCounted
## Geometry checks for terrain seams, in metres with a small tolerance instead of rounding: edges of
## triangle meshes in a shared plane are clipped to an interval, cut at every vertex that lies on
## them and paired by orientation; corners are checked by the angle the incident triangles fill.

const EPSILON := 0.00001


## Directed edges of the triangles (but not of downward faces) that lie in the plane, as
## [Vector2(along, y), Vector2(along, y)].
static func plane_edges(arrays: Array, origin: Vector3, plane: float, along_z: bool) -> Array:
	var result := []
	if arrays.is_empty():
		return result
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	for first in range(0, indices.size(), 3):
		# The underside of a voxel slab is not part of the visible surface that has to close.
		if normals[indices[first]].y < -0.5:
			continue
		for corner in 3:
			var from := vertices[indices[first + corner]] + origin
			var to := vertices[indices[first + (corner + 1) % 3]] + origin
			if absf(_across(from, along_z) - plane) < EPSILON * 10.0:
				if absf(_across(to, along_z) - plane) < EPSILON * 10.0:
					result.append([_along(from, along_z), _along(to, along_z)])
	return result


## Edges whose count differs from that of their opposite twin (one each, or equally many where two
## faces lie back to back in the plane, as a step band does over a voxel face), after clipping to
## [low, high] and cutting at every vertex lying on an edge. Vertical edges on the interval ends
## belong to the neighbour tile.
static func count_open(edges: Array, low: float, high: float) -> int:
	return open_edges(edges, low, high).size()


## The unpaired pieces of `count_open` as [from, to] points.
static func open_edges(edges: Array, low: float, high: float) -> Array:
	var clipped := []
	var points: Array[Vector2] = []
	for edge: Array in edges:
		var piece := _clip(edge[0], edge[1], low, high)
		if not piece.is_empty():
			clipped.append(piece)
			points.append(piece[0])
			points.append(piece[1])
	var ids := {}
	var ends := {}
	var counts := {}
	for piece: Array in clipped:
		var cuts := _cut(piece[0], piece[1], points)
		for index in cuts.size() - 1:
			var key := Vector2i(_id(cuts[index], ids), _id(cuts[index + 1], ids))
			counts[key] = counts.get(key, 0) + 1
			ends[key] = [cuts[index], cuts[index + 1]]
	var open := []
	for key: Vector2i in counts:
		if counts[key] != counts.get(Vector2i(key.y, key.x), 0):
			open.append(ends[key])
	return open


## Sum of the angles (top view) of all triangles with a corner at `corner_xz`, and how many.
static func fan_at(sources: Array, corner_xz: Vector2) -> Dictionary:
	var angle := 0.0
	var count := 0
	for source: Array in sources:
		var arrays: Array = source[0]
		var origin: Vector3 = source[1]
		if arrays.is_empty():
			continue
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		for first in range(0, indices.size(), 3):
			var found := _fan_corner(vertices, indices, first, origin, corner_xz)
			if found > 0.0:
				angle += found
				count += 1
	return {"angle": angle, "count": count}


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
				var shared := (
					minf(spans[first][1], spans[second][1])
					- maxf(spans[first][0], spans[second][0])
				)
				worst = maxf(worst, shared)
	return worst


static func _across(point: Vector3, along_z: bool) -> float:
	return point.x if along_z else point.z


static func _along(point: Vector3, along_z: bool) -> Vector2:
	return Vector2(point.z if along_z else point.x, point.y)


static func _clip(from: Vector2, to: Vector2, low: float, high: float) -> Array:
	if absf(from.x - to.x) < EPSILON:
		if from.x > low + EPSILON and from.x < high - EPSILON:
			return [from, to]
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


static func _fan_corner(
	vertices: PackedVector3Array,
	indices: PackedInt32Array,
	first: int,
	origin: Vector3,
	corner: Vector2
) -> float:
	var flat: Array[Vector2] = []
	var at := -1
	for slot in 3:
		var point := vertices[indices[first + slot]] + origin
		flat.append(Vector2(point.x, point.z))
		if flat[slot].distance_to(corner) < EPSILON * 10.0:
			at = slot
	if at < 0:
		return 0.0
	var first_arm := flat[(at + 1) % 3] - flat[at]
	var second_arm := flat[(at + 2) % 3] - flat[at]
	if absf(first_arm.cross(second_arm)) < EPSILON * EPSILON:
		return 0.0
	return absf(first_arm.angle_to(second_arm))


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
