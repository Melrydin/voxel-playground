extends GutTest
## TerrainSeam joins a terrain tile to a tile one level coarser along their shared border.

const MAP := 4100
## River axis (fraction of the map) that crosses the planes x = 2048 or z = 2048 near the tiles.
const RIVER_ON_X_PLANE := 0.4995
const RIVER_ON_Z_PLANE := 0.41
const RIVER_ON_STEP_Z_PLANE := 0.32
const RIVER_ON_BOTH := 0.47
const RIVER_ON_ZERO_X := 0.24
const RIVER_ON_ZERO_Z := 0.09
const MAP_EDGE := 4102
## River axes that cross the plane x = 1024 at the map edge (z 4096..4102) for the clipped level-0 case.
const CLIPPED_RIVERS := [0.26336565, 0.26360944]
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
## Level-0 tiles (voxel meshes) and their level-1 step neighbours.
const ZERO_CASES := [
	[Vector3i(3, 0, 0), Vector3i(2, 1, 0), Vector2i.RIGHT, RIVER_ON_ZERO_X],
	[Vector3i(4, 0, 0), Vector3i(1, 1, 0), Vector2i.LEFT, RIVER_ON_ZERO_X],
	[Vector3i(1, 0, 1), Vector3i(0, 1, 1), Vector2i.DOWN, RIVER_ON_ZERO_Z],
	[Vector3i(1, 0, 2), Vector3i(0, 1, 0), Vector2i.UP, RIVER_ON_ZERO_Z],
]
## A fine tile with a coarser neighbour on two sides at once: [fine key, [[coarse key, side]...], diagonal].
## Odd tile indices have the coarser neighbour on their + side, even ones on their - side.
const CORNER_CASES := [
	[
		Vector3i(1, 2, 1),
		[[Vector3i(1, 3, 0), Vector2i.RIGHT], [Vector3i(0, 3, 1), Vector2i.DOWN]],
		Vector3i(1, 3, 1)
	],
	[
		Vector3i(1, 2, 2),
		[[Vector3i(1, 3, 1), Vector2i.RIGHT], [Vector3i(0, 3, 0), Vector2i.UP]],
		Vector3i(1, 3, 0)
	],
	[
		Vector3i(2, 2, 1),
		[[Vector3i(0, 3, 0), Vector2i.LEFT], [Vector3i(1, 3, 1), Vector2i.DOWN]],
		Vector3i(0, 3, 1)
	],
	[
		Vector3i(2, 2, 2),
		[[Vector3i(0, 3, 1), Vector2i.LEFT], [Vector3i(1, 3, 0), Vector2i.UP]],
		Vector3i(0, 3, 0)
	],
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


func _make_params(river_x: float = 0.22, map_size: int = MAP) -> OverworldParams:
	var params := OverworldParams.new()
	params.map_size = map_size
	params.river_x = river_x
	params.river_width = 0 if river_x == 0.22 else 80
	params.puddle_count = 0
	params.grass_tuft_density = 0.0
	params.flower_density = 0.0
	params.terrain_color8 = false
	return params


func _plan(
	sides: Array[Vector2i], lower_cover: bool = false, finer: Array[Vector2i] = []
) -> TerrainSeam.Plan:
	var plan := TerrainSeam.Plan.new()
	plan.coarser = sides
	plan.finer = finer
	plan.lower = lower_cover
	return plan


func _build(
	key: Vector3i, plan: TerrainSeam.Plan = null, river_x: float = 0.22, map_size: int = MAP
) -> Dictionary:
	var sides := [] if plan == null else plan.coarser + plan.finer
	var cache_key := [key, sides, plan != null and plan.lower, river_x, map_size]
	if not _built.has(cache_key):
		_built[cache_key] = FarRegionBuild.build(_make_params(river_x, map_size), key, plan)
	return _built[cache_key]


# Ohne gröberen Nachbarn bleibt die Kachel unverändert
func test_plan_without_coarser_sides_changes_nothing() -> void:
	for key in [Vector3i(1, 2, 0), Vector3i(3, 1, 0), Vector3i(3, 0, 0)]:
		assert_eq(_build(key, _plan([])).terrain, _build(key).terrain, str(key))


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


# Ein feinerer Nachbar wird vermerkt, damit die Stufenkachel dort keine eigene Wand baut
func test_plan_for_marks_finer_neighbours() -> void:
	var step := Vector3i(2, 1, 1)
	var tiles: Array[Vector3i] = [step, Vector3i(6, 0, 2), Vector3i(6, 0, 3), Vector3i(1, 1, 1)]
	var plan := TerrainSeam.plan_for(step, tiles, false)
	assert_eq(plan.finer, [Vector2i.RIGHT] as Array[Vector2i])
	assert_true(plan.coarser.is_empty())


# Jede Innenkante der gemeinsamen Ebene hat genau eine Gegenkante
func test_level_two_borders_are_watertight_on_every_side() -> void:
	for case in SIDE_CASES:
		assert_eq(_open_edges(case, true), 0, "level 2 | 3 across %s" % case[2])


func test_level_one_borders_are_watertight_on_every_side() -> void:
	for case in STEP_CASES:
		assert_eq(_open_edges(case, true), 0, "level 1 | 2 across %s" % case[2])


# Das Voxelnetz der Stufe 0 besitzt die Naht zur Stufe 1 und schließt sie am Ufer
func test_level_zero_voxel_mesh_joins_level_one_across_the_riverbank() -> void:
	for case in ZERO_CASES:
		assert_eq(_open_edges(case, true), 0, "level 0 | 1 across %s" % case[2])


# Ohne Naht klafft dieselbe Kante in jedem Fall; die Tests oben prüfen also etwas
func test_unjoined_borders_are_open() -> void:
	for case in SIDE_CASES + STEP_CASES + ZERO_CASES:
		var open := _open_edges(case, false)
		assert_gt(open, 0, "no join across %s at level %d" % [case[2], case[0].y])


# Alle vier Eckkombinationen: beide Seiten dicht, am Eckpunkt hat jede Kante in 3D genau eine Gegenkante
func test_corner_combinations_close_both_sides_in_3d() -> void:
	for case in CORNER_CASES:
		var sides: Array[Vector2i] = []
		for neighbour: Array in case[1]:
			sides.append(neighbour[1])
		var fine := _build(case[0], _plan(sides), RIVER_ON_BOTH)
		var around := [fine]
		for neighbour: Array in case[1]:
			var coarse := _build(neighbour[0], null, RIVER_ON_BOTH)
			around.append(coarse)
			assert_eq(
				_between(fine, coarse, neighbour[1]), 0, "%s across %s" % [case[0], neighbour[1]]
			)
		around.append(_build(case[2], null, RIVER_ON_BOTH))
		var problems := SeamChecker.star_problems(_sources(around), _corner_of(fine.area, sides))
		assert_eq(problems, 0, "tile %s corner: one ray in, one out" % case[0])


# Wasser bleibt auf einer Welthöhe, flach und tief, mit und ohne Naht
func test_water_stays_on_one_world_height_beside_the_seam() -> void:
	var key := Vector3i(1, 2, 0)
	var joined := _build(key, _plan([Vector2i.RIGHT]), 0.4995)
	var loose := _build(key, null, 0.4995)
	var top := (_make_params(0.4995).ground_y - 1) * 0.05
	assert_eq(_water_tops(joined), _water_tops(loose))
	assert_eq(_water_tops(_build(Vector3i(1, 3, 0), null, 0.4995)), [snappedf(top, 0.0001)])
	assert_eq(_water_tops(joined), [snappedf(top, 0.0001)])
	var shades: Dictionary = {}
	for uv: Vector2 in joined.terrain.water[Mesh.ARRAY_TEX_UV]:
		shades[uv] = true
	assert_gte(shades.size(), 2, "shallow and deep water both present")


# --seam=lower senkt nur die trockene Zusatzabdeckung und überdeckt keine Anschlussfläche
func test_lower_cover_leaves_water_and_surface_alone() -> void:
	for case in [SIDE_CASES[0], STEP_CASES[0], ZERO_CASES[0]]:
		var key: Vector3i = case[0]
		var plan := _plan([case[2]])
		var joined := _build(key, plan, case[3])
		var lowered := _build(key, _plan([case[2]], true), case[3])
		assert_eq(lowered.terrain.water, joined.terrain.water, str(key))
		assert_gt(
			lowered.terrain.opaque[Mesh.ARRAY_VERTEX].size(),
			joined.terrain.opaque[Mesh.ARRAY_VERTEX].size()
		)
		assert_eq(_up_facing(lowered), _up_facing(joined))
		assert_lte(_lowest(lowered), _lowest(joined))
		assert_eq(_overlap(lowered, case[2]), 0.0, "no faces share the plane area at %s" % key)


# Trockene Kante über Wasser: Anschlussfläche 40 -> 39, Abdeckung nur im Rest 39 -> 36
func test_lower_cover_only_fills_what_the_join_face_leaves() -> void:
	var border := _border(PackedFloat64Array([0.0, 0.2]), [Vector2i(39, 1)], [Vector2i(38, 2)])
	border.lower = true
	TerrainSeam.add_bands(border)
	var arrays := border.ground.to_arrays()
	var overlap := SeamChecker.max_overlap(arrays, Vector2i.RIGHT, 0.0, 0.0, 0.2, 16)
	assert_eq(overlap, 0.0)
	var heights := PackedFloat64Array()
	for point: Vector3 in arrays[Mesh.ARRAY_VERTEX]:
		heights.append(snappedf(point.y / 0.05, 0.001))
	assert_eq(heights.size(), 8, "two quads")
	assert_eq(heights.count(40.0) + heights.count(39.0) + heights.count(36.0), 8)
	assert_eq(heights.count(36.0), 2)


# Ein auf 6 Voxel gekürzter letzter Abschnitt wird nach echten Koordinaten (4 von 6) gewichtet
func test_clipped_last_span_interpolates_with_real_coordinates() -> void:
	var border := _border(
		PackedFloat64Array([0.0, 0.2, 0.3]), [Vector2i(39, 1), Vector2i(39, 1)], [Vector2i(39, 1)]
	)
	border.line = [Vector2i(39, 1), Vector2i(43, 1)]
	border.vertex_heights = PackedFloat64Array([40.0, 41.0, 44.0])
	border.vertex_indices = PackedInt32Array([0, 1, 2])
	border.ground.vertices = PackedVector3Array([Vector3.ZERO, Vector3.ZERO, Vector3.ZERO])
	TerrainSeam.snap_vertices(border)
	assert_almost_eq(border.vertex_heights[1], 40.0 + 4.0 * 4.0 / 6.0, 0.0001)
	assert_almost_eq(border.ground.vertices[1].y, border.vertex_heights[1] * 0.05, 0.0001)
	TerrainSeam.add_bands(border)
	assert_eq(border.ground.vertices.size(), 3, "snapped fine edge and coarse line agree, no band")


# Die Kante am Kartenrand: gekürzte Kachel gegen ihre grobe Nachbarin, dicht
func test_tile_clipped_by_the_map_edge_stays_watertight() -> void:
	var fine := _build(Vector3i(1, 2, 4), _plan([Vector2i.RIGHT]), RIVER_ON_X_PLANE, MAP_EDGE)
	var coarse := _build(Vector3i(1, 3, 2), null, RIVER_ON_X_PLANE, MAP_EDGE)
	assert_eq(fine.area.size.y, 6)
	assert_eq(_between(fine, coarse, Vector2i.RIGHT), 0)


# Unsymmetrischer Schnitt (bei 4/5 der Strecke) und eine grobe Kante, die über das Kachelende läuft
func test_asymmetric_crossing_and_coarse_edge_across_the_tile_end_close() -> void:
	var border := _border(PackedFloat64Array([0.0, 0.2]), [Vector2i(45, 1)], [Vector2i(40, 1)])
	var fine := PackedFloat64Array([46.0, 43.0])
	var coarse := PackedFloat64Array([42.0, 44.0])
	TerrainSeam._add_band(border, 0, Vector2(0.0, 0.2), fine, coarse)
	var edges: Array = (
		SeamChecker.plane_edges(border.ground.to_arrays(), Vector3.ZERO, 0.0, true).surface
	)
	edges.append([Vector2(0.0, 46.0 * 0.05), Vector2(0.2, 43.0 * 0.05)])
	edges.append([Vector2(0.3, 45.0 * 0.05), Vector2(-0.1, 41.0 * 0.05)])
	assert_gt(edges.size(), 2)
	assert_eq(SeamChecker.count_open(edges, 0.0, 0.2), 0)
	edges.append([Vector2(0.1, 0.0), Vector2(0.15, 0.2)])
	assert_gt(SeamChecker.count_open(edges, 0.0, 0.2), 0, "a stray edge is reported")


# Was die Prüfung nicht zählt, ist erklärt: Ränder des Intervalls und die Unterseite der Voxelplatte
func test_checker_accounts_for_interval_ends_and_slab_undersides() -> void:
	for case in SIDE_CASES + STEP_CASES + ZERO_CASES:
		var side: Vector2i = case[2]
		var fine := _build(case[0], _plan([side]), case[3])
		var coarse_plan := _plan([], false, [-side]) if case[0].y == 0 else null
		var lists := _lists(fine, _build(case[1], coarse_plan, case[3]), side)
		assert_eq(SeamChecker.end_problems(lists.surface, lists.low, lists.high), 0, str(case))
		var length := SeamChecker.length_within(lists.underside, lists.low, lists.high)
		if case[0].y > 0:
			assert_eq(length, 0.0, "far tiles have no underside %s" % case[2])
			continue
		assert_almost_eq(length, lists.high - lists.low, 0.001, "one underside strip, level 0")
		for edge: Array in lists.fine_underside:
			assert_almost_eq(edge[0].y, _lowest(fine), 0.0001)
			assert_almost_eq(edge[1].y, _lowest(fine), 0.0001)


# Fein am Kartenrand (6 Voxel) neben einer Stufenkachel: nur die feine Seite baut die Naht
func test_level_zero_clipped_by_the_map_edge_beside_a_level_one_tile() -> void:
	var fine_key := Vector3i(3, 0, 16)
	var coarse_key := Vector3i(2, 1, 8)
	var tiles: Array[Vector3i] = [fine_key, coarse_key]
	var fine_plan := TerrainSeam.plan_for(fine_key, tiles, false)
	var coarse_plan := TerrainSeam.plan_for(coarse_key, tiles, false)
	assert_eq(fine_plan.coarser, [Vector2i.RIGHT] as Array[Vector2i])
	assert_eq(coarse_plan.finer, [Vector2i.LEFT] as Array[Vector2i])
	for river_x in CLIPPED_RIVERS:
		var fine := _build(fine_key, fine_plan, river_x, MAP_EDGE)
		var coarse := _build(coarse_key, coarse_plan, river_x, MAP_EDGE)
		assert_eq(fine.area.size.y, 6)
		assert_eq(_between(fine, coarse, Vector2i.RIGHT), 0, "river %s" % river_x)
		var loose := _build(fine_key, null, river_x, MAP_EDGE)
		assert_gt(
			_between(loose, coarse, Vector2i.RIGHT), 0, "no fine band: open, river %s" % river_x
		)
		var walled := _build(coarse_key, _plan([]), river_x, MAP_EDGE)
		var doubled := _between(fine, walled, Vector2i.RIGHT)
		assert_gt(
			doubled, 0, "a coarse wall beside the fine band doubles faces, river %s" % river_x
		)


# --seam kennt join und lower; alles andere bleibt beim Standard und wird gewarnt
func test_experiment_flag_seam_accepts_join_and_lower_only() -> void:
	assert_eq(ExperimentFlags.parse({}).seam_mode, ExperimentFlags.SEAM_JOIN)
	assert_eq(ExperimentFlags.parse({"seam": "join"}).seam_mode, ExperimentFlags.SEAM_JOIN)
	assert_eq(ExperimentFlags.parse({"seam": "lower"}).seam_mode, ExperimentFlags.SEAM_LOWER)
	assert_eq(ExperimentFlags.parse({"seam": "bogus"}).seam_mode, ExperimentFlags.SEAM_JOIN)
	assert_push_warning("ignoring --seam=bogus (join or lower)")


func _border(
	along: PackedFloat64Array, fine: Array[Vector2i], coarse: Array[Vector2i]
) -> TerrainSeam.Border:
	var border := TerrainSeam.Border.new()
	border.direction = Vector2i.RIGHT
	border.along = along
	border.cell_columns = fine
	border.cells = coarse
	border.line = [coarse[0], coarse[0]]
	border.liquids = PackedByteArray([0, 0, 1])
	border.uvs = PackedVector2Array([Vector2.ZERO, Vector2.ZERO, Vector2.ZERO])
	border.ground = VoxelMeshArrays.SurfaceBuilder.new()
	border.water = VoxelMeshArrays.SurfaceBuilder.new()
	border.voxel_size = 0.05
	border.cover_depth = 4.0
	return border


func _open_edges(case: Array, joined: bool) -> int:
	var side: Vector2i = case[2]
	var fine := _build(case[0], _plan([side]) if joined else null, case[3])
	var coarse_plan: TerrainSeam.Plan = null
	if case[0].y == 0:
		coarse_plan = _plan([], false, [-side])
	return _between(fine, _build(case[1], coarse_plan, case[3]), side)


## Open edges in the plane the fine tile shares with `coarse` across `side`.
func _between(fine: Dictionary, coarse: Dictionary, side: Vector2i) -> int:
	var lists := _lists(fine, coarse, side)
	return SeamChecker.count_open(lists.surface, lists.low, lists.high)


## The surface and underside edges of both tiles in their shared plane, and the shared interval.
func _lists(fine: Dictionary, coarse: Dictionary, side: Vector2i) -> Dictionary:
	var along_z := side.x != 0
	var area: Rect2i = fine.area
	var lists := {"surface": [], "underside": [], "fine_underside": []}
	lists.low = (area.position.y if along_z else area.position.x) * 0.05
	lists.high = (area.end.y if along_z else area.end.x) * 0.05
	for tile in [fine, coarse]:
		for arrays: Array in [tile.terrain.opaque, tile.terrain.water]:
			var found := SeamChecker.plane_edges(
				arrays, tile.origin, _plane_metres(area, side), along_z
			)
			lists.surface.append_array(found.surface)
			lists.underside.append_array(found.underside)
			if tile == fine:
				lists.fine_underside.append_array(found.underside)
	return lists


func _plane_metres(area: Rect2i, side: Vector2i) -> float:
	match side:
		Vector2i.RIGHT:
			return area.end.x * 0.05
		Vector2i.LEFT:
			return area.position.x * 0.05
		Vector2i.DOWN:
			return area.end.y * 0.05
	return area.position.y * 0.05


func _corner_of(area: Rect2i, sides: Array[Vector2i]) -> Vector2:
	var x := area.end.x if sides.has(Vector2i.RIGHT) else area.position.x
	var y := area.end.y if sides.has(Vector2i.DOWN) else area.position.y
	return Vector2(x, y) * 0.05


func _sources(tiles: Array) -> Array:
	var sources := []
	for tile: Dictionary in tiles:
		sources.append([tile.terrain.opaque, tile.origin])
		sources.append([tile.terrain.water, tile.origin])
	return sources


## The largest height over which two faces that face `side` share the plane of the tile's border,
## in the tile's local metres.
func _overlap(tile: Dictionary, side: Vector2i) -> float:
	var area: Rect2i = tile.area
	var origin: Vector3 = tile.origin
	var along_z := side.x != 0
	var shift: float = origin.z if along_z else origin.x
	var low: float = (area.position.y if along_z else area.position.x) * 0.05 - shift
	var high: float = (area.end.y if along_z else area.end.x) * 0.05 - shift
	var plane: float = _plane_metres(area, side) - (origin.x if along_z else origin.z)
	return SeamChecker.max_overlap(tile.terrain.opaque, side, plane, low, high, 64)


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


# Die Eckprüfung ist empfindlich: ein offenes Dreieck an der Ecke hat keine Gegenkanten
func test_star_check_reports_an_open_corner() -> void:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3.ZERO, Vector3.RIGHT, Vector3.BACK])
	arrays[Mesh.ARRAY_INDEX] = PackedInt32Array([0, 1, 2])
	assert_gt(SeamChecker.star_problems([[arrays, Vector3.ZERO]], Vector2.ZERO), 0)
