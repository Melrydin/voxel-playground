extends GutTest
## TerrainSeam joins a terrain tile to a tile one level coarser along their shared border.

const MAP := 4100
## River axis (fraction of the map) that crosses the planes x = 2048 or z = 2048 near the tiles.
const RIVER_ON_X_PLANE := 0.4995
const RIVER_ON_Z_PLANE := 0.41
const RIVER_ON_STEP_Z_PLANE := 0.32
const RIVER_ON_BOTH := 0.47
const SIDES: Array[Vector2i] = [Vector2i.RIGHT, Vector2i.LEFT, Vector2i.DOWN, Vector2i.UP]
## Level-2 tiles and their level-3 neighbours: [fine key, coarse key, side of the fine tile, river_x].
const SIDE_CASES := [
	[Vector3i(1, 2, 0), Vector3i(1, 3, 0), Vector2i.RIGHT, RIVER_ON_X_PLANE],
	[Vector3i(2, 2, 0), Vector3i(0, 3, 0), Vector2i.LEFT, RIVER_ON_X_PLANE],
	[Vector3i(1, 2, 1), Vector3i(0, 3, 1), Vector2i.DOWN, RIVER_ON_Z_PLANE],
	[Vector3i(1, 2, 2), Vector3i(0, 3, 0), Vector2i.UP, RIVER_ON_Z_PLANE],
]
## Level-1 tiles and their level-2 neighbours.
const STEP_CASES := [
	[Vector3i(3, 1, 0), Vector3i(2, 2, 0), Vector2i.RIGHT, RIVER_ON_X_PLANE],
	[Vector3i(4, 1, 0), Vector3i(1, 2, 0), Vector2i.LEFT, RIVER_ON_X_PLANE],
	[Vector3i(2, 1, 1), Vector3i(1, 2, 1), Vector2i.DOWN, RIVER_ON_STEP_Z_PLANE],
	[Vector3i(2, 1, 2), Vector3i(1, 2, 0), Vector2i.UP, RIVER_ON_STEP_Z_PLANE],
]
## A fine tile with a coarser neighbour on two sides at once: [fine key, [[coarse key, side]...]].
## Odd tile indices have the coarser neighbour on their + side, even ones on their - side.
const CORNER_CASES := [
	[Vector3i(1, 2, 1), [[Vector3i(1, 3, 0), Vector2i.RIGHT], [Vector3i(0, 3, 1), Vector2i.DOWN]]],
	[Vector3i(1, 2, 2), [[Vector3i(1, 3, 1), Vector2i.RIGHT], [Vector3i(0, 3, 0), Vector2i.UP]]],
	[Vector3i(2, 2, 1), [[Vector3i(0, 3, 0), Vector2i.LEFT], [Vector3i(1, 3, 1), Vector2i.DOWN]]],
	[Vector3i(2, 2, 2), [[Vector3i(0, 3, 1), Vector2i.LEFT], [Vector3i(1, 3, 0), Vector2i.UP]]],
]

var _built := {}


# Grobe Stützpunkte
func test_perf_25_1() -> void:
	assert_eq(TerrainSeam.edge_height(40, 43, false), 40.0)


# Zwischenpunkt
func test_perf_25_2() -> void:
	assert_eq(TerrainSeam.edge_height(40, 43, true), 41.5)


# Wasserspiegel
func test_perf_25_3() -> void:
	assert_eq(TerrainSeam.lower(1.95, 0.1, true), 1.95)


func _make_params(river_x: float = 0.22) -> OverworldParams:
	var params := OverworldParams.new()
	params.map_size = MAP
	params.river_x = river_x
	params.river_width = 0 if river_x == 0.22 else 80
	params.puddle_count = 0
	params.terrain_color8 = false
	return params


func _plan(sides: Array[Vector2i], lower_cover: bool = false) -> TerrainSeam.Plan:
	var plan := TerrainSeam.Plan.new()
	plan.coarser = sides
	plan.lower = lower_cover
	return plan


func _build(key: Vector3i, plan: TerrainSeam.Plan = null, river_x: float = 0.22) -> Dictionary:
	var sides := [] if plan == null else plan.coarser
	var cache_key := [key, sides, plan != null and plan.lower, river_x]
	if not _built.has(cache_key):
		_built[cache_key] = FarRegionBuild.build(_make_params(river_x), key, plan)
	return _built[cache_key]


# Ohne gröberen Nachbarn bleibt die Kachel unverändert
func test_plan_without_coarser_sides_changes_nothing() -> void:
	var key := Vector3i(1, 2, 0)
	assert_eq(_build(key, _plan([])).terrain, _build(key).terrain)
	var step_key := Vector3i(3, 1, 0)
	assert_eq(_build(step_key, _plan([])).terrain, _build(step_key).terrain)


# Nur die gröbere Seite zählt, gleiche und feinere Nachbarn nicht
func test_plan_for_marks_only_coarser_neighbours() -> void:
	var odd := Vector3i(5, 2, 5)
	var even := Vector3i(4, 2, 4)
	var cases := [
		[odd, Vector3i(3, 3, 2), Vector2i.RIGHT],
		[odd, Vector3i(2, 3, 3), Vector2i.DOWN],
		[even, Vector3i(1, 3, 2), Vector2i.LEFT],
		[even, Vector3i(2, 3, 1), Vector2i.UP],
	]
	for case in cases:
		var tiles: Array[Vector3i] = [case[0], case[1]]
		var plan := TerrainSeam.plan_for(case[0], tiles, false)
		assert_eq(plan.coarser, [case[2]] as Array[Vector2i], str(case[2]))
	var same: Array[Vector3i] = [odd, Vector3i(4, 2, 5), Vector3i(5, 2, 4), Vector3i(6, 1, 5)]
	assert_true(TerrainSeam.plan_for(odd, same, false).coarser.is_empty())
	var corner: Array[Vector3i] = [odd, Vector3i(3, 3, 2), Vector3i(2, 3, 3)]
	var both := TerrainSeam.plan_for(odd, corner, true)
	assert_eq(both.coarser, [Vector2i.RIGHT, Vector2i.DOWN] as Array[Vector2i])
	assert_true(both.lower)


# Jede Innenkante der gemeinsamen Ebene kommt genau zweimal vor, entgegengesetzt orientiert
func test_level_two_borders_are_watertight_on_every_side() -> void:
	for case in SIDE_CASES:
		assert_eq(_open_edges(case, true), 0, "level 2 | 3 across %s" % case[2])


func test_level_one_borders_are_watertight_on_every_side() -> void:
	for case in STEP_CASES:
		assert_eq(_open_edges(case, true), 0, "level 1 | 2 across %s" % case[2])


# Ohne Naht klafft dieselbe Kante in jedem Fall; der Test oben prüft also etwas
func test_unjoined_borders_are_open() -> void:
	for case in SIDE_CASES + STEP_CASES:
		assert_gt(
			_open_edges(case, false), 0, "no join across %s at level %d" % [case[2], case[0].y]
		)


# Alle vier Eckkombinationen: beide Seiten dicht, die Ecke bleibt auf dem groben Stützpunkt
func test_corner_combinations_close_both_sides() -> void:
	for case in CORNER_CASES:
		var sides: Array[Vector2i] = []
		for neighbour: Array in case[1]:
			sides.append(neighbour[1])
		var fine := _build(case[0], _plan(sides), RIVER_ON_BOTH)
		for neighbour: Array in case[1]:
			var coarse := _build(neighbour[0], null, RIVER_ON_BOTH)
			assert_eq(
				_count_open_edges(fine, coarse, neighbour[1]),
				0,
				"%s across %s" % [case[0], neighbour[1]]
			)
		var loose := _build(case[0], null, RIVER_ON_BOTH)
		for corner in [Vector2(0, 0), Vector2(51.2, 0), Vector2(0, 51.2), Vector2(51.2, 51.2)]:
			assert_eq(_height_at(fine, corner), _height_at(loose, corner), "corner %s" % corner)


# Wasser bleibt auf einer Welthöhe, flach und tief, mit und ohne Naht
func test_water_stays_on_one_world_height_beside_the_seam() -> void:
	var key := Vector3i(1, 2, 0)
	var joined := _build(key, _plan([Vector2i.RIGHT]), 0.4995)
	var loose := _build(key, null, 0.4995)
	var top := (_river_params().ground_y - 1) * 0.05
	assert_eq(_water_tops(joined), _water_tops(loose))
	assert_eq(_water_tops(_build(Vector3i(1, 3, 0), null, 0.4995)), [snappedf(top, 0.0001)])
	assert_eq(_water_tops(joined), [snappedf(top, 0.0001)])
	var shades: Dictionary = {}
	for uv: Vector2 in joined.terrain.water[Mesh.ARRAY_TEX_UV]:
		shades[uv] = true
	assert_gte(shades.size(), 2, "shallow and deep water both present")


# --seam=lower senkt nur die trockene Zusatzabdeckung
func test_lower_cover_leaves_water_and_surface_alone() -> void:
	var key := Vector3i(1, 2, 0)
	var joined := _build(key, _plan([Vector2i.RIGHT]), 0.4995)
	var lowered := _build(key, _plan([Vector2i.RIGHT], true), 0.4995)
	assert_eq(lowered.terrain.water, joined.terrain.water)
	assert_gt(
		lowered.terrain.opaque[Mesh.ARRAY_VERTEX].size(),
		joined.terrain.opaque[Mesh.ARRAY_VERTEX].size()
	)
	assert_eq(_up_facing(lowered), _up_facing(joined))
	assert_lt(_lowest(lowered), _lowest(joined))


func _open_edges(case: Array, joined: bool) -> int:
	var side: Vector2i = case[2]
	var fine := _build(case[0], _plan([side]) if joined else null, case[3])
	return _count_open_edges(fine, _build(case[1], null, case[3]), side)


func _river_params() -> OverworldParams:
	return _make_params(0.4995)


func _water_tops(tile: Dictionary) -> Array:
	var tops := {}
	var normals: PackedVector3Array = tile.terrain.water[Mesh.ARRAY_NORMAL]
	var vertices: PackedVector3Array = tile.terrain.water[Mesh.ARRAY_VERTEX]
	for index in vertices.size():
		if normals[index] == Vector3.UP:
			tops[snappedf(vertices[index].y, 0.0001)] = true
	var heights := tops.keys()
	heights.sort()
	return heights


func _up_facing(tile: Dictionary) -> Array:
	var points := []
	var normals: PackedVector3Array = tile.terrain.opaque[Mesh.ARRAY_NORMAL]
	var vertices: PackedVector3Array = tile.terrain.opaque[Mesh.ARRAY_VERTEX]
	for index in vertices.size():
		if normals[index] == Vector3.UP:
			points.append(vertices[index])
	return points


func _lowest(tile: Dictionary) -> float:
	var lowest := INF
	for point: Vector3 in tile.terrain.opaque[Mesh.ARRAY_VERTEX]:
		lowest = minf(lowest, point.y)
	return lowest


func _height_at(tile: Dictionary, local: Vector2) -> float:
	for point: Vector3 in tile.terrain.opaque[Mesh.ARRAY_VERTEX]:
		if is_equal_approx(point.x, local.x) and is_equal_approx(point.z, local.y):
			return point.y
	return NAN


## Directed edges of both tiles that lie in their shared plane, cut at every vertex on them, that
## do not meet an opposite twin exactly once. Units are half voxels.
func _count_open_edges(fine: Dictionary, coarse: Dictionary, side: Vector2i) -> int:
	var along_z := side.x != 0
	var plane := _plane_half_voxels(fine, side)
	var range_fine := _along_range(fine, along_z)
	var edges: Array = []
	var points := {}
	for tile in [fine, coarse]:
		for edge in _plane_edges(tile, plane, along_z):
			if edge[0].x >= range_fine.x and edge[0].x <= range_fine.y:
				if edge[1].x >= range_fine.x and edge[1].x <= range_fine.y:
					edges.append(edge)
					points[edge[0]] = true
					points[edge[1]] = true
	var counts := {}
	for edge in edges:
		var pieces := _split_edge(edge[0], edge[1], points.keys())
		for index in pieces.size() - 1:
			var key := Vector4i(
				pieces[index].x, pieces[index].y, pieces[index + 1].x, pieces[index + 1].y
			)
			counts[key] = counts.get(key, 0) + 1
	var open := 0
	for key: Vector4i in counts:
		var reverse := Vector4i(key.z, key.w, key.x, key.y)
		if counts[key] != 1 or counts.get(reverse, 0) != 1:
			open += 1
	return open


func _plane_half_voxels(fine: Dictionary, side: Vector2i) -> int:
	var area: Rect2i = fine.area
	match side:
		Vector2i.RIGHT:
			return area.end.x * 2
		Vector2i.LEFT:
			return area.position.x * 2
		Vector2i.DOWN:
			return area.end.y * 2
	return area.position.y * 2


func _along_range(fine: Dictionary, along_z: bool) -> Vector2i:
	var area: Rect2i = fine.area
	if along_z:
		return Vector2i(area.position.y * 2, area.end.y * 2)
	return Vector2i(area.position.x * 2, area.end.x * 2)


## Edges in the plane as [Vector2i(along, y), Vector2i(along, y)], from each triangle's winding.
func _plane_edges(tile: Dictionary, plane: int, along_z: bool) -> Array:
	var result := []
	for arrays: Array in [tile.terrain.opaque, tile.terrain.water]:
		if not arrays.is_empty():
			result.append_array(_surface_edges(arrays, tile.origin, plane, along_z))
	return result


func _surface_edges(arrays: Array, origin: Vector3, plane: int, along_z: bool) -> Array:
	var result := []
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	for first in range(0, indices.size(), 3):
		for corner in 3:
			var from := _half_units(vertices[indices[first + corner]] + origin, along_z)
			var to := _half_units(vertices[indices[first + (corner + 1) % 3]] + origin, along_z)
			if from.z == plane and to.z == plane and from != to:
				result.append([Vector2i(from.x, from.y), Vector2i(to.x, to.y)])
	return result


## (along, height, plane) in half voxels.
func _half_units(point: Vector3, along_z: bool) -> Vector3i:
	var scale := 2.0 / 0.05
	var along := point.z if along_z else point.x
	var plane := point.x if along_z else point.z
	return Vector3i(roundi(along * scale), roundi(point.y * scale), roundi(plane * scale))


func _split_edge(from: Vector2i, to: Vector2i, points: Array) -> Array[Vector2i]:
	var inner: Array[Vector2i] = []
	var direction := to - from
	for point: Vector2i in points:
		var offset := point - from
		var cross := offset.x * direction.y - offset.y * direction.x
		var along := offset.x * direction.x + offset.y * direction.y
		if cross == 0 and along > 0 and along < direction.length_squared():
			inner.append(point)
	inner.sort_custom(
		func(a: Vector2i, b: Vector2i) -> bool:
			return (a - from).length_squared() < (b - from).length_squared()
	)
	var pieces: Array[Vector2i] = [from]
	pieces.append_array(inner)
	pieces.append(to)
	return pieces


# --seam kennt join und lower; alles andere bleibt beim Standard
func test_experiment_flag_seam_accepts_join_and_lower_only() -> void:
	assert_eq(ExperimentFlags.parse({}).seam_mode, ExperimentFlags.SEAM_JOIN)
	assert_eq(ExperimentFlags.parse({"seam": "lower"}).seam_mode, ExperimentFlags.SEAM_LOWER)
	assert_eq(ExperimentFlags.parse({"seam": "bogus"}).seam_mode, ExperimentFlags.SEAM_JOIN)
