extends GutTest
## What the plane checks of test_terrain_seam leave out is accounted for here: the ends of the shared
## interval meet their mates in the sibling tiles, the underside strip of a voxel slab is covered
## segment by segment, corners are checked on real 3D segments, and plants on a level-0 border keep
## their faces.

const MAP := 4100
const X_RIVER := 0.4995
const Z_RIVER := 0.41
const STEP_Z_RIVER := 0.32
const ZERO_X_RIVER := 0.24
const ZERO_Z_RIVER := 0.09
## [fine key, coarse key, side of the fine tile, river_x]: levels 2|3, 1|2 and 0|1.
const CASES := [
	[Vector3i(1, 2, 0), Vector3i(1, 3, 0), Vector2i.RIGHT, X_RIVER],
	[Vector3i(2, 2, 0), Vector3i(0, 3, 0), Vector2i.LEFT, X_RIVER],
	[Vector3i(1, 2, 1), Vector3i(0, 3, 1), Vector2i.DOWN, Z_RIVER],
	[Vector3i(1, 2, 2), Vector3i(0, 3, 0), Vector2i.UP, Z_RIVER],
	[Vector3i(3, 1, 0), Vector3i(2, 2, 0), Vector2i.RIGHT, X_RIVER],
	[Vector3i(4, 1, 0), Vector3i(1, 2, 0), Vector2i.LEFT, X_RIVER],
	[Vector3i(2, 1, 1), Vector3i(1, 2, 1), Vector2i.DOWN, STEP_Z_RIVER],
	[Vector3i(2, 1, 2), Vector3i(1, 2, 0), Vector2i.UP, STEP_Z_RIVER],
	[Vector3i(3, 0, 0), Vector3i(2, 1, 0), Vector2i.RIGHT, ZERO_X_RIVER],
	[Vector3i(4, 0, 0), Vector3i(1, 1, 0), Vector2i.LEFT, ZERO_X_RIVER],
	[Vector3i(1, 0, 1), Vector3i(0, 1, 1), Vector2i.DOWN, ZERO_Z_RIVER],
	[Vector3i(1, 0, 2), Vector3i(0, 1, 0), Vector2i.UP, ZERO_Z_RIVER],
]

var _built := {}


func _params(river_x: float) -> OverworldParams:
	var params := OverworldParams.new()
	params.map_size = MAP
	params.river_x = river_x
	params.river_width = 80
	params.puddle_count = 0
	params.grass_tuft_density = 0.0
	params.flower_density = 0.0
	params.terrain_color8 = false
	return params


func _plan(sides: Array[Vector2i], finer: Array[Vector2i] = []) -> TerrainSeam.Plan:
	var plan := TerrainSeam.Plan.new()
	plan.coarser = sides
	plan.finer = finer
	return plan


func _build(key: Vector3i, plan: TerrainSeam.Plan, river_x: float) -> Dictionary:
	var sides := [] if plan == null else plan.coarser + plan.finer
	var cache_key := [key, sides, river_x]
	if not _built.has(cache_key):
		_built[cache_key] = FarRegionBuild.build(_params(river_x), key, plan)
	return _built[cache_key]


## Neighbours along the border that share the same coarse tile and lie inside the map.
func _siblings(case: Array) -> Array[Vector3i]:
	var key: Vector3i = case[0]
	var coarse: Vector3i = case[1]
	var side: Vector2i = case[2]
	var step := Vector3i(0, 0, 1) if side.x != 0 else Vector3i(1, 0, 0)
	var result: Array[Vector3i] = []
	for sign in [-1, 1]:
		var sibling: Vector3i = key + step * sign
		var along: int = sibling.z if side.x != 0 else sibling.x
		var parent: int = coarse.z if side.x != 0 else coarse.x
		var inside := (sibling.x << (8 + key.y)) < MAP and (sibling.z << (8 + key.y)) < MAP
		if along >= 0 and along >> 1 == parent and inside:
			result.append(sibling)
	return result


func _plane_metres(area: Rect2i, side: Vector2i) -> float:
	match side:
		Vector2i.RIGHT:
			return area.end.x * 0.05
		Vector2i.LEFT:
			return area.position.x * 0.05
		Vector2i.DOWN:
			return area.end.y * 0.05
	return area.position.y * 0.05


func _interval(area: Rect2i, side: Vector2i) -> Vector2:
	if side.x != 0:
		return Vector2(area.position.y, area.end.y) * 0.05
	return Vector2(area.position.x, area.end.x) * 0.05


func _fines(case: Array) -> Array[Dictionary]:
	var side: Vector2i = case[2]
	var fines: Array[Dictionary] = [_build(case[0], _plan([side]), case[3])]
	for sibling in _siblings(case):
		fines.append(_build(sibling, _plan([side]), case[3]))
	return fines


# Die Intervallenden treffen ihre Gegenstücke in den Nachbarkacheln: über das ganze Band streng 1 + 1
func test_interval_ends_meet_their_mates_in_the_sibling_tiles() -> void:
	for case in CASES:
		var side: Vector2i = case[2]
		var coarse_plan := _plan([], [-side]) if case[0].y == 0 else null
		var tiles := _fines(case) + [_build(case[1], coarse_plan, case[3])]
		var low := INF
		var high := -INF
		var edges := []
		for tile: Dictionary in tiles:
			var span := _interval(tile.area, side)
			if tile != tiles.back():
				low = minf(low, span.x)
				high = maxf(high, span.y)
			for arrays: Array in [tile.terrain.opaque, tile.terrain.water]:
				var found := SeamChecker.plane_edges(
					arrays, tile.origin, _plane_metres(tiles[0].area, side), side.x != 0
				)
				edges.append_array(found.surface)
		assert_eq(SeamChecker.count_open(edges, low, high), 0, "with siblings %s" % [case])
		# Only the outer ends remain, on the map edge, where nothing could mate them.
		assert_eq(SeamChecker.end_problems(edges, low, high), 0, "outer ends %s" % [case])


# Die Unterseite der Voxelplatte (Stufe 0) deckt das Intervall lückenlos, ohne Doppelung
func test_slab_underside_is_covered_segment_by_segment() -> void:
	for case in CASES:
		var side: Vector2i = case[2]
		for tile in _fines(case):
			var span := _interval(tile.area, side)
			var plane := _plane_metres(tile.area, side)
			var found := {"surface": [], "underside": []}
			for arrays: Array in [tile.terrain.opaque, tile.terrain.water]:
				var part := SeamChecker.plane_edges(arrays, tile.origin, plane, side.x != 0)
				found.underside.append_array(part.underside)
				found.surface.append_array(part.surface)
			if case[0].y > 0:
				assert_true(found.underside.is_empty(), "far tiles have no underside %s" % [case])
				continue
			assert_eq(SeamChecker.underside_problems(found.underside, span.x, span.y), 0, str(case))
			for edge: Array in found.underside:
				assert_almost_eq(edge[0].y, _lowest(tile), 0.0001)


func test_underside_check_rejects_a_duplicate_and_a_gap() -> void:
	var strip := [Vector2(0.0, 1.0), Vector2(0.1, 1.0)]
	assert_eq(SeamChecker.underside_problems([strip], 0.0, 0.1), 0)
	assert_gt(SeamChecker.underside_problems([strip, strip], 0.0, 0.1), 0, "a duplicate")
	assert_gt(SeamChecker.underside_problems([strip], 0.0, 0.2), 0, "a gap")


# Gegenbeispiel: (O,A,B) und (O,2B,2A) haben je eine Kante hinein und heraus, aber A-2A und B-2B fehlen
func test_corner_check_rejects_unmatched_spans_beyond_the_vertices() -> void:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array(
		[
			Vector3.ZERO,
			Vector3(0.1, 0, 0.1),
			Vector3(0.1, 0, 0.2),
			Vector3(0.2, 0, 0.4),
			Vector3(0.2, 0, 0.2)
		]
	)
	arrays[Mesh.ARRAY_INDEX] = PackedInt32Array([0, 1, 2, 0, 3, 4])
	assert_gt(SeamChecker.corner_problems([[arrays, Vector3.ZERO]], Vector2.ZERO), 0)


# Pflanzen an der Randspalte behalten ihre Seitenflächen; der Rest der Ebene bleibt dicht
func test_border_plants_keep_their_faces_toward_the_coarse_tile() -> void:
	var params := OverworldParams.new()
	params.map_size = 2000
	var plan := _plan([Vector2i.RIGHT])
	var fine := FarRegionBuild.build(params, Vector3i(3, 0, 0), plan)
	var coarse := FarRegionBuild.build(params, Vector3i(2, 1, 0), _plan([], [Vector2i.LEFT]))
	var loose := FarRegionBuild.build(params, Vector3i(3, 0, 0))
	var plane := 1024 * 0.05
	var top := (params.ground_y + 1) * 0.05
	var kept := _faces_above(fine.terrain.opaque, fine.origin, plane, top)
	assert_gt(kept, 0, "the border plants have side faces above the terrain top")
	assert_eq(
		kept,
		_faces_above(loose.terrain.opaque, loose.origin, plane, top),
		"none of them were removed"
	)
	var edges := []
	for tile in [fine, coarse]:
		for arrays: Array in [tile.terrain.opaque, tile.terrain.water]:
			edges.append_array(SeamChecker.plane_edges(arrays, tile.origin, plane, true).surface)
	assert_eq(SeamChecker.count_open(edges, 0.0, 256 * 0.05), 0)


## Triangles in the plane that face +X and lie wholly at or above `top`.
func _faces_above(arrays: Array, origin: Vector3, plane: float, top: float) -> int:
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var count := 0
	for first in range(0, indices.size(), 3):
		var inside := normals[indices[first]] == Vector3.RIGHT
		for corner in 3:
			var vertex := vertices[indices[first + corner]] + origin
			inside = inside and absf(vertex.x - plane) < 0.00001 and vertex.y >= top - 0.00001
		count += int(inside)
	return count


func _lowest(tile: Dictionary) -> float:
	var lowest := INF
	for point: Vector3 in tile.terrain.opaque[Mesh.ARRAY_VERTEX]:
		lowest = minf(lowest, point.y)
	return lowest
