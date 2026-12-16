class_name SeamChecker
extends RefCounted
## Geometry checks for terrain seams, in metres with a small tolerance instead of rounding: edges of
## triangle meshes in a shared plane are clipped to an interval, cut at every vertex that lies on
## them and paired by orientation. `unmatched_segments` does the same in 3D for every edge that
## touches a region, over the edge's whole length.

enum Rim { INSIDE, MAP, PATCH }

const EPSILON := 0.00001
## Points closer than this are one point, and a point closer than this to an edge lies on it.
const TOLERANCE := EPSILON * 2.0
## Top-view cell (metres) of the lookup for points lying on an edge.
const GRID := 0.25
## Offset (metres) of the four probes around a segment that tell the tile union's rim from its inside.
const PROBE := 0.001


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


## Segments in 3D that break the closure rule, as [from, to, forward count, backward count]. The
## edges whose top view touches `region` are checked over their whole length; their mates may come
## from any edge of the sources. Every triangle edge whose top-view bounds meet the bounds of the
## touching edges is cut at every welded vertex lying on it, so the pieces of overlapping edges line
## up. A piece of a touching edge must then occur exactly once per direction. Pieces on the map edge
## (both ends on one of the boundary lines of `bounds`) may occur at most once per direction, as their
## mates would lie outside the map. A piece that reaches the rim of `areas` inside the map is reported:
## the patch of tiles is too small to vouch for it. Downward faces are left out, as in `plane_edges`.
## Nothing touching the region is reported as one problem, so the check cannot pass vacuously.
static func unmatched_segments(
	sources: Array, areas: Array[Rect2], bounds: Rect2, region: Rect2
) -> Array:
	var reach := region.grow(TOLERANCE)
	var footprint := _touching_footprint(sources, reach)
	if footprint.position == Vector2.INF:
		return [["no edge touches the region", region]]
	var candidates := _candidate_edges(sources, footprint.grow(TOLERANCE), reach)
	var welder := Welder.new()
	var counted := _count_segments(candidates, welder)
	var problems := []
	for key: Vector2i in counted.checked:
		var forward: int = counted.counts[key]
		var backward: int = counted.counts.get(Vector2i(key.y, key.x), 0)
		var from: Vector3 = welder.points[key.x]
		var to: Vector3 = welder.points[key.y]
		var rim := _rim_of(from, to, areas, bounds)
		var allowed := 1 if rim == Rim.MAP else 0
		var exact := forward == 1 and backward == 1
		if rim == Rim.PATCH or not (exact or (forward <= allowed and backward <= allowed)):
			problems.append([from, to, forward, backward])
	return problems


## Problems of the underside strips in [low, high], segment by segment: a piece that is repeated,
## has a twin, or a stretch of the interval that no piece covers.
static func underside_problems(edges: Array, low: float, high: float) -> int:
	var counted := _count_pieces(edges, low, high, false)
	var problems := 0
	var spans := []
	for key: Vector2i in counted.counts:
		if counted.counts[key] != 1 or counted.counts.has(Vector2i(key.y, key.x)):
			problems += 1
		var piece: Array = counted.ends[key]
		spans.append([minf(piece[0].x, piece[1].x), maxf(piece[0].x, piece[1].x)])
	spans.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	var reached := low
	for span: Array in spans:
		if span[0] > reached + EPSILON:
			problems += 1
		reached = maxf(reached, span[1])
	if reached < high - EPSILON:
		problems += 1
	return problems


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


static func _id(point: Vector2, welder: Welder) -> int:
	return welder.id_of(Vector3(point.x, point.y, 0.0))


static func _count_pieces(edges: Array, low: float, high: float, ends: bool) -> Dictionary:
	var clipped := []
	var points: Array[Vector2] = []
	for edge: Array in edges:
		var piece := _clip(edge[0], edge[1], low, high, ends)
		if not piece.is_empty():
			clipped.append(piece)
			points.append(piece[0])
			points.append(piece[1])
	var welder := Welder.new()
	var result := {"counts": {}, "ends": {}}
	for piece: Array in clipped:
		var cuts := _cut(piece[0], piece[1], points)
		for index in cuts.size() - 1:
			var key := Vector2i(_id(cuts[index], welder), _id(cuts[index + 1], welder))
			result.counts[key] = result.counts.get(key, 0) + 1
			result.ends[key] = [cuts[index], cuts[index + 1]]
	return result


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


static func _triangle_edges(source: Array) -> Array:
	var edges := []
	var arrays: Array = source[0]
	if arrays.is_empty():
		return edges
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var origin: Vector3 = source[1]
	for first in range(0, indices.size(), 3):
		if normals[indices[first]].y < -0.5:
			continue
		for corner in 3:
			var from := vertices[indices[first + corner]] + origin
			edges.append([from, vertices[indices[first + (corner + 1) % 3]] + origin])
	return edges


## Top-view bounds of all edges that touch `reach`; position INF when there is none.
static func _touching_footprint(sources: Array, reach: Rect2) -> Rect2:
	var footprint := Rect2(Vector2.INF, Vector2.ZERO)
	for source: Array in sources:
		for edge: Array in _triangle_edges(source):
			if _touches(_top(edge[0]), _top(edge[1]), reach):
				var bounds := Rect2(_top(edge[0]), Vector2.ZERO).expand(_top(edge[1]))
				footprint = bounds if footprint.position == Vector2.INF else footprint.merge(bounds)
	return footprint


## Edges whose top-view bounds meet `span`, as [from, to, touches reach].
static func _candidate_edges(sources: Array, span: Rect2, reach: Rect2) -> Array:
	var candidates := []
	for source: Array in sources:
		for edge: Array in _triangle_edges(source):
			var top_from := _top(edge[0])
			var top_to := _top(edge[1])
			if Rect2(top_from, Vector2.ZERO).expand(top_to).intersects(span, true):
				candidates.append([edge[0], edge[1], _touches(top_from, top_to, reach)])
	return candidates


static func _top(point: Vector3) -> Vector2:
	return Vector2(point.x, point.z)


static func _touches(from: Vector2, to: Vector2, rect: Rect2) -> bool:
	if rect.has_point(from) or rect.has_point(to):
		return true
	var corners := [
		rect.position,
		Vector2(rect.end.x, rect.position.y),
		rect.end,
		Vector2(rect.position.x, rect.end.y)
	]
	for side in 4:
		if (
			Geometry2D.segment_intersects_segment(from, to, corners[side], corners[(side + 1) % 4])
			!= null
		):
			return true
	return false


## Welds all endpoints, cuts every edge at the welded points on it and counts the directed pieces;
## `checked` holds the pieces of edges that touch the region.
static func _count_segments(candidates: Array, welder: Welder) -> Dictionary:
	for edge: Array in candidates:
		welder.id_of(edge[0])
		welder.id_of(edge[1])
	var grid := {}
	for id in welder.points.size():
		var cell := _grid_cell(_top(welder.points[id]))
		if not grid.has(cell):
			grid[cell] = []
		grid[cell].append(id)
	var result := {"counts": {}, "checked": {}}
	for edge: Array in candidates:
		var chain := _chain(edge[0], edge[1], welder, grid)
		for index in chain.size() - 1:
			var key := Vector2i(chain[index], chain[index + 1])
			result.counts[key] = result.counts.get(key, 0) + 1
			if edge[2]:
				result.checked[key] = true
	return result


static func _grid_cell(point: Vector2) -> Vector2i:
	return Vector2i((point / GRID).floor())


## Welded ids from `from` to `to`, with every welded point lying on the edge in between.
static func _chain(from: Vector3, to: Vector3, welder: Welder, grid: Dictionary) -> Array[int]:
	var first := welder.id_of(from)
	var last := welder.id_of(to)
	var chain: Array[int] = [first]
	if first == last:
		return chain
	var direction := to - from
	var length := direction.length()
	var low := _grid_cell(_top(from).min(_top(to)) - Vector2.ONE * TOLERANCE)
	var high := _grid_cell(_top(from).max(_top(to)) + Vector2.ONE * TOLERANCE)
	var inner := []
	for x in range(low.x, high.x + 1):
		for y in range(low.y, high.y + 1):
			for id: int in grid.get(Vector2i(x, y), []):
				var offset: Vector3 = welder.points[id] - from
				var along := offset.dot(direction) / length
				var aside := (offset - direction * (along / length)).length()
				if (
					id != first
					and id != last
					and along > 0.0
					and along < length
					and aside < TOLERANCE
				):
					inner.append([along, id])
	inner.sort_custom(func(a: Array, b: Array) -> bool: return a[0] < b[0])
	for entry: Array in inner:
		chain.append(entry[1])
	chain.append(last)
	return chain


## Whether a segment lies on the map edge (both ends on one boundary line within TOLERANCE), on
## the rim of the tile patch inside the map (a probe beside its midpoint is in the map but in no
## area), or inside the tile union.
static func _rim_of(from: Vector3, to: Vector3, areas: Array[Rect2], bounds: Rect2) -> Rim:
	var lines := [bounds.position.x, bounds.end.x, bounds.position.y, bounds.end.y]
	for index in lines.size():
		var axis := 0 if index < 2 else 2
		if (
			absf(from[axis] - lines[index]) < TOLERANCE
			and absf(to[axis] - lines[index]) < TOLERANCE
		):
			return Rim.MAP
	var middle := _top((from + to) * 0.5)
	for probe in [Vector2(-1, -1), Vector2(-1, 1), Vector2(1, -1), Vector2(1, 1)]:
		var point: Vector2 = middle + probe * PROBE
		if (
			bounds.has_point(point)
			and not areas.any(func(area: Rect2) -> bool: return area.has_point(point))
		):
			return Rim.PATCH
	return Rim.INSIDE


## Gives all points within TOLERANCE of a known point that point's id; ids count up from 0 in the
## order new points arrive. Every point of a bucket is kept, and the neighbouring buckets are
## searched too, so two distinct points never share an id because they fell into one bucket.
class Welder:
	extends RefCounted

	const CELL := 0.0001
	const TOLERANCE := 0.00002

	var points: Array[Vector3] = []
	var _buckets := {}

	func id_of(point: Vector3) -> int:
		var cell := Vector3i((point / CELL).round())
		for dx in range(-1, 2):
			for dy in range(-1, 2):
				for dz in range(-1, 2):
					for id: int in _buckets.get(cell + Vector3i(dx, dy, dz), []):
						if points[id].distance_to(point) < TOLERANCE:
							return id
		points.append(point)
		if not _buckets.has(cell):
			_buckets[cell] = []
		_buckets[cell].append(points.size() - 1)
		return points.size() - 1
