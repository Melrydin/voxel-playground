@tool
class_name TerrainSeam
extends RefCounted
## Joins a terrain tile to a neighbour one level coarser. The finer tile owns the join: its border
## vertices snap to the coarse border line and vertical bands close what is left between the two
## profiles. Heights are in voxel units (the top face of voxel y is y + 1), geometry in metres.

const DIRECTIONS: Array[Vector2i] = [Vector2i.RIGHT, Vector2i.LEFT, Vector2i.DOWN, Vector2i.UP]


## Which sides of a tile have a coarser neighbour, and whether the dry cover is lowered.
class Plan:
	var coarser: Array[Vector2i] = []
	## Sides whose neighbours are finer; their owners build the join, so this tile adds no wall there.
	var finer: Array[Vector2i] = []
	var lower := false

	func has_coarser(direction: Vector2i) -> bool:
		return coarser.has(direction)

	func has_finer(direction: Vector2i) -> bool:
		return finer.has(direction)


## One side of a fine tile and the coarse samples along it. `along` holds the fine vertex
## positions in tile metres; `line` the coarse vertex columns on the border (two fine segments
## each) and `cells` the coarse cell columns, whose origin is the border only on the + sides.
class Border:
	var direction: Vector2i
	var plane := 0.0
	var along := PackedFloat64Array()
	var cell_columns: Array[Vector2i] = []
	var vertex_indices := PackedInt32Array()
	var vertex_heights := PackedFloat64Array()
	var line: Array[Vector2i] = []
	var cells: Array[Vector2i] = []
	var ground: VoxelMeshArrays.SurfaceBuilder
	var water: VoxelMeshArrays.SurfaceBuilder
	var liquids := PackedByteArray()
	var uvs := PackedVector2Array()
	var voxel_size := 0.05
	var cover_depth := 0.0  # voxel units, one fine cell
	var lower := false
	## The coarse neighbour is a step tile: flat cells instead of a sloping height profile.
	var coarse_steps := false


## Height of a fine border vertex that meets a coarse segment: even vertices are coarse endpoints,
## odd ones lie halfway on the straight coarse segment.
static func edge_height(a: int, b: int, odd: bool) -> float:
	if odd:
		return (a + b) / 2.0
	return float(a)


## The dry cover's lower edge. Water keeps its world height.
static func lower(y: float, depth: float, water: bool) -> float:
	return y if water else y - depth


static func plan_for(key: Vector3i, tiles: Array[Vector3i], lower_cover: bool) -> Plan:
	var leaves := {}
	for tile in tiles:
		leaves[tile] = true
	return plan_from_leaves(key, leaves, lower_cover)


static func plan_from_leaves(key: Vector3i, leaves: Dictionary, lower_cover: bool) -> Plan:
	var plan := Plan.new()
	plan.lower = lower_cover
	var edge := TerrainRings.BASE_TILE_VOXELS << key.y
	var centre := Vector2i(key.x, key.z) * edge + Vector2i.ONE * (edge >> 1)
	for direction in DIRECTIONS:
		var probe := centre + direction * ((edge >> 1) + 1)
		var coarse := Vector3i(
			floori(probe.x / (edge * 2.0)), key.y + 1, floori(probe.y / (edge * 2.0))
		)
		if leaves.has(coarse):
			plan.coarser.append(direction)
		elif key.y > 0 and _has_finer(key, probe, direction, leaves):
			plan.finer.append(direction)
	return plan


## Finer tiles line the side in two halves. A half may lie outside the map, so either one counts.
static func _has_finer(
	key: Vector3i, probe: Vector2i, direction: Vector2i, leaves: Dictionary
) -> bool:
	var edge := TerrainRings.BASE_TILE_VOXELS << key.y
	var half := edge / 2.0
	var shift := Vector2i(-direction.y, direction.x) * (edge >> 2)
	for point in [probe + shift, probe - shift]:
		if leaves.has(Vector3i(floori(point.x / half), key.y - 1, floori(point.y / half))):
			return true
	return false


## Fills `line` and `cells` from the sampler. Samples lie on the border line and, for the − sides,
## one coarse stride inside the neighbour, where its cell origins are.
static func sample_coarse(border: Border, sampler: FarSurface, area: Rect2i, stride: int) -> void:
	var direction := border.direction
	var along_x := direction.y != 0
	var start := area.position.x if along_x else area.position.y
	var length := area.size.x if along_x else area.size.y
	var plane := _plane_voxels(area, direction)
	var positive := direction.x > 0 or direction.y > 0
	var cell_plane := plane if positive else plane - stride
	var count := ceili(float(length) / stride)
	for index in count + 1:
		var along := start + mini(index * stride, length)
		border.line.append(_sample_at(sampler, plane, along, along_x))
		if index < count:
			border.cells.append(
				border.line[index] if positive else _sample_at(sampler, cell_plane, along, along_x)
			)


## Snaps the odd border vertices to the straight coarse segment between their even neighbours.
static func snap_vertices(border: Border) -> void:
	var heights := border.vertex_heights
	for index in range(1, heights.size() - 1, 2):
		var weight := _weight(border.along, index - 1, index, index + 1)
		heights[index] = _blend(
			int(border.vertex_heights[index - 1]), int(border.vertex_heights[index + 1]), weight
		)
		var vertex := border.vertex_indices[index]
		border.ground.vertices[vertex].y = heights[index] * border.voxel_size
	border.vertex_heights = heights


static func add_bands(border: Border) -> void:
	for segment in border.cell_columns.size():
		var span := Vector2(border.along[segment], border.along[segment + 1])
		var coarse := _coarse_heights(border, segment)
		if span.y <= span.x or coarse.is_empty():
			continue
		var fine := _fine_heights(border, segment)
		_add_band(border, segment, span, fine, coarse)
		if border.lower:
			_add_cover(border, segment, span, fine, coarse)


static func _plane_voxels(area: Rect2i, direction: Vector2i) -> int:
	match direction:
		Vector2i.RIGHT:
			return area.end.x
		Vector2i.LEFT:
			return area.position.x
		Vector2i.DOWN:
			return area.end.y
	return area.position.y


static func _sample_at(sampler: FarSurface, plane: int, along: int, along_x: bool) -> Vector2i:
	var last := sampler.get_map_size() - 1
	var point := Vector2i(along, plane) if along_x else Vector2i(plane, along)
	return sampler.sample_column(clampi(point.x, 0, last), clampi(point.y, 0, last))


static func _is_liquid(border: Border, column: Vector2i) -> bool:
	return border.liquids[column.y] == 1


static func _land_height(border: Border, column: Vector2i) -> int:
	return column.x + 1 + border.liquids[column.y]


## Where along[middle] lies between along[first] and along[last], by real coordinates, so a clipped
## last span at the map edge is not treated as a full one.
static func _weight(along: PackedFloat64Array, first: int, middle: int, last: int) -> float:
	var span := along[last] - along[first]
	return 0.5 if span <= 0.0 else (along[middle] - along[first]) / span


static func _blend(start: int, end: int, weight: float) -> float:
	if is_equal_approx(weight, 0.5):
		return edge_height(start, end, true)
	return lerpf(start, end, weight)


## The coarse border profile over one fine segment, or empty where the coarse side is off the map.
static func _coarse_heights(border: Border, segment: int) -> PackedFloat64Array:
	var index := segment >> 1
	if index >= border.cells.size():
		return PackedFloat64Array()
	var cell := border.cells[index]
	if cell.y == 0:
		return PackedFloat64Array()
	if border.coarse_steps or _is_liquid(border, cell):
		return PackedFloat64Array([cell.x + 1.0, cell.x + 1.0])
	if index + 1 >= border.line.size():
		return PackedFloat64Array()
	var first := border.line[index]
	var second := border.line[index + 1]
	if first.y == 0 or second.y == 0:
		return PackedFloat64Array()
	var start := _land_height(border, first)
	var end := _land_height(border, second)
	var last := border.along.size() - 1
	var from := index * 2
	var to := mini(from + 2, last)
	return PackedFloat64Array(
		[
			_blend(start, end, _weight(border.along, from, segment, to)),
			_blend(start, end, _weight(border.along, from, segment + 1, to))
		]
	)


static func _fine_heights(border: Border, segment: int) -> PackedFloat64Array:
	var cell := border.cell_columns[segment]
	if border.vertex_heights.is_empty() or _is_liquid(border, cell):
		return PackedFloat64Array([cell.x + 1.0, cell.x + 1.0])
	return PackedFloat64Array([border.vertex_heights[segment], border.vertex_heights[segment + 1]])


static func _add_band(
	border: Border,
	segment: int,
	span: Vector2,
	fine: PackedFloat64Array,
	coarse: PackedFloat64Array
) -> void:
	var gap := Vector2(fine[0] - coarse[0], fine[1] - coarse[1])
	var fine_column := border.cell_columns[segment]
	var coarse_column := border.cells[segment >> 1]
	if gap.x * gap.y >= 0.0:
		var outward := gap.x + gap.y >= 0.0
		var high := Vector2(maxf(fine[0], coarse[0]), maxf(fine[1], coarse[1]))
		var low := Vector2(minf(fine[0], coarse[0]), minf(fine[1], coarse[1]))
		_emit(border, span, high, low, outward, fine_column if outward else coarse_column)
		return
	_add_crossing_band(border, segment, span, fine, coarse)


## The profiles cross inside the segment: one triangle on each side of the crossing.
static func _add_crossing_band(
	border: Border,
	segment: int,
	span: Vector2,
	fine: PackedFloat64Array,
	coarse: PackedFloat64Array
) -> void:
	var gap := Vector2(fine[0] - coarse[0], fine[1] - coarse[1])
	var fine_column := border.cell_columns[segment]
	var coarse_column := border.cells[segment >> 1]
	var share := gap.x / (gap.x - gap.y)
	var along := lerpf(span.x, span.y, share)
	var meet := lerpf(fine[0], fine[1], share)
	var first_high := Vector2(maxf(fine[0], coarse[0]), meet)
	var first_low := Vector2(minf(fine[0], coarse[0]), meet)
	var first_outward := gap.x > 0.0
	var first_column := fine_column if first_outward else coarse_column
	_emit(border, Vector2(span.x, along), first_high, first_low, first_outward, first_column)
	var second_high := Vector2(meet, maxf(fine[1], coarse[1]))
	var second_low := Vector2(meet, minf(fine[1], coarse[1]))
	var second_outward := gap.y > 0.0
	var second_column := fine_column if second_outward else coarse_column
	_emit(border, Vector2(along, span.y), second_high, second_low, second_outward, second_column)


## The extra dry cover under `--seam=lower`: a skirt hanging one fine cell below the joined edge.
## It only fills what the join face does not already cover, so no two faces share a plane area.
static func _add_cover(
	border: Border,
	segment: int,
	span: Vector2,
	fine: PackedFloat64Array,
	coarse: PackedFloat64Array
) -> void:
	var column := border.cell_columns[segment]
	var water := _is_liquid(border, column)
	var depth := border.cover_depth
	var drop := Vector2(lower(fine[0], depth, water), lower(fine[1], depth, water))
	var shares := PackedFloat64Array([0.0, 1.0])
	for profile: Variant in [fine, drop]:
		var gap0: float = profile[0] - coarse[0]
		var gap1: float = profile[1] - coarse[1]
		if gap0 * gap1 < 0.0:
			shares.append(gap0 / (gap0 - gap1))
	shares.sort()
	for index in shares.size() - 1:
		_add_cover_piece(
			border, span, fine, coarse, drop, Vector2(shares[index], shares[index + 1]), column
		)


static func _add_cover_piece(
	border: Border,
	span: Vector2,
	fine: PackedFloat64Array,
	coarse: PackedFloat64Array,
	drop: Vector2,
	shares: Vector2,
	column: Vector2i
) -> void:
	if shares.y - shares.x <= 0.0:
		return
	var high := Vector2()
	var low := Vector2()
	for end in 2:
		var share := shares[end]
		var top := minf(lerpf(fine[0], fine[1], share), lerpf(coarse[0], coarse[1], share))
		high[end] = top
		low[end] = minf(lerpf(drop.x, drop.y, share), top)
	var part := Vector2(lerpf(span.x, span.y, shares.x), lerpf(span.x, span.y, shares.y))
	_emit(border, part, high, low, true, column)


## A vertical face in the border plane between two height profiles (voxel units), facing the
## neighbour when `outward`, otherwise the fine tile. Ends where the heights meet collapse to a triangle.
static func _emit(
	border: Border, span: Vector2, high: Vector2, low: Vector2, outward: bool, column: Vector2i
) -> void:
	var normal_direction := border.direction if outward else -border.direction
	var increasing := normal_direction == Vector2i.RIGHT or normal_direction == Vector2i.UP
	var first := 0 if increasing else 1
	var second := 1 - first
	var corners := [
		_point(border, span[first], low[first]),
		_point(border, span[second], low[second]),
		_point(border, span[second], high[second]),
		_point(border, span[first], high[first]),
	]
	var points := PackedVector3Array()
	for index in 4:
		if not corners[index].is_equal_approx(corners[(index + 1) % 4]):
			points.append(corners[index])
	if points.size() >= 3:
		_add_face(border, points, normal_direction, column)


static func _point(border: Border, along: float, height: float) -> Vector3:
	if border.direction.x != 0:
		return Vector3(border.plane, height * border.voxel_size, along)
	return Vector3(along, height * border.voxel_size, border.plane)


static func _add_face(
	border: Border, points: PackedVector3Array, direction: Vector2i, column: Vector2i
) -> void:
	var liquid := _is_liquid(border, column)
	var surface := border.water if liquid else border.ground
	var shade := 1.0 if liquid else (0.82 if direction.x != 0 else 0.72)
	var color := Color(shade, shade, shade)
	var normal := Vector3(direction.x, 0, direction.y)
	var uv := border.uvs[column.y]
	if points.size() == 4:
		surface.add_corners(
			points, normal, PackedColorArray([color, color, color, color]), uv, false
		)
		return
	var first := surface.vertices.size()
	for point in points:
		surface.vertices.append(point)
		surface.normals.append(normal)
		surface.colors.append(color)
		surface.uvs.append(uv)
	surface.indices.append_array([first, first + 1, first + 2])
