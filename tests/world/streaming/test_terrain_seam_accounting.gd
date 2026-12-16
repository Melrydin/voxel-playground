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

## Every interior end of the shared intervals of CASES, with a river whose bank lies on the end
## column: [case index, end in voxels, river_x].
const END_CASES := [
	[0, 2048, 0.5114399273],
	[1, 2048, 0.5114399273],
	[2, 2048, 0.5116838298],
	[3, 2048, 0.5116838298],
	[4, 1024, 0.5058363416],
	[5, 1024, 0.5255924392],
	[6, 1024, 0.2760802440],
	[6, 2048, 0.5258363416],
	[7, 1024, 0.2758363416],
	[7, 2048, 0.5255924392],
	[8, 512, 0.2354088251],
	[9, 512, 0.2551649227],
	[10, 512, 0.1305307764],
	[11, 512, 0.1302868739],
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
	var sides := [] if plan == null else [plan.coarser, plan.finer]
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
		var tiles := _fines(case) + [_build(case[1], _plan([], [-side]), case[3])]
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
		# Each end piece stands alone here; on the map edge nothing could mate it, and at an interior
		# end test_interior_interval_ends_close_with_the_tiles_beyond finds its mate.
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


# Gegenbeispiel in voller Größe: (O,A,B) und (O,2B,2A) treffen sich an O, aber A-2A und B-2B haben
# keine Gegenkante. Die Kanten werden über ihre ganze Länge geprüft, nicht nur nahe der Ecke.
func test_whole_length_check_rejects_unmatched_tails_beyond_the_region() -> void:
	var points := [
		Vector3.ZERO, Vector3(1, 0, 1), Vector3(1, 0, 2), Vector3(2, 0, 4), Vector3(2, 0, 2)
	]
	var open := _unmatched(_mesh(points, [0, 1, 2, 0, 3, 4]))
	var pieces := []
	for problem: Array in open:
		pieces.append([problem[0], problem[1]])
	pieces.sort()
	assert_eq(pieces, [[Vector3(1, 0, 2), Vector3(2, 0, 4)], [Vector3(2, 0, 2), Vector3(1, 0, 1)]])
	assert_eq(_unmatched(_mesh(points, [0, 1, 2, 0, 2, 1])), [], "back to back closes")


# Zwei verschiedene Punkte im selben Quantisierungsfach behalten verschiedene IDs; ein geschlossenes
# Tetraeder mit genau so einem Paar bleibt geschlossen
func test_welding_keeps_near_but_distinct_points_apart() -> void:
	var welder := SeamChecker.Welder.new()
	var ids := [
		welder.id_of(Vector3.ZERO),
		welder.id_of(Vector3(0.00004, 0, 0)),
		welder.id_of(Vector3(1, 0, 0)),
		welder.id_of(Vector3(0.000001, 0, 0)),
	]
	assert_eq(ids, [0, 1, 2, 0])
	var straddle := SeamChecker.Welder.new()
	assert_eq(straddle.id_of(Vector3(0.0000499, 0, 0)), straddle.id_of(Vector3(0.0000501, 0, 0)))
	var points := [Vector3.ZERO, Vector3(0.00004, 0, 0), Vector3(0, 0.1, 0), Vector3(0, 0, 0.1)]
	var tetrahedron := _mesh(points, [0, 1, 2, 0, 3, 1, 0, 2, 3, 1, 3, 2])
	assert_eq(_unmatched(tetrahedron), [])
	var near := Vector2(0.00004, 0)
	var pairs := [
		[Vector2.ZERO, near],
		[near, Vector2.ZERO],
		[Vector2.ONE, Vector2(2, 1)],
		[Vector2(2, 1), Vector2.ONE]
	]
	assert_eq(SeamChecker.count_open(pairs, -1.0, 3.0), 0, "the plane check welds the same way")


# Jedes Intervallende im Karteninneren, mit einem Ufer auf der Endspalte: dort hat jedes Stück seine
# Gegenkante in den vier Kacheln, die sich an diesem Ende treffen. Ohne die Naht der feinen Kachel
# nach dem Ende fehlt sie, die Prüfung sieht also etwas.
func test_interior_interval_ends_close_with_the_tiles_beyond() -> void:
	var listed := []
	for entry in END_CASES:
		listed.append([entry[0], entry[1]])
	assert_eq(listed, _interior_ends(), "the table names every interior end")
	for entry in END_CASES:
		var case: Array = CASES[entry[0]].duplicate()
		case[3] = entry[2]
		var end: float = entry[1] * 0.05
		assert_eq(_end_column(case, end, _tiles_at_end(case, entry[1], true)), [], str(entry))
		var unjoined := _end_column(case, end, _tiles_at_end(case, entry[1], false))
		assert_gt(unjoined.size(), 0, "without the band after the end %s" % [entry])


func test_lone_face_at_an_end_column_is_reported() -> void:
	var lone := _mesh([Vector3(0, 0, 0), Vector3(0, 0, 1), Vector3(0, 1, 1)], [0, 1, 2])
	var areas: Array[Rect2] = [Rect2(-2, -2, 4, 4)]
	var found := SeamChecker.unmatched_segments(
		[[lone, Vector3.ZERO]], areas, areas[0], Rect2(0, 1, 0, 0)
	)
	assert_eq(found.size(), 3, "no edge of the lone face has a mate")


# Nur Stücke genau auf dem Kartenrand dürfen allein stehen; ein offenes Dreieck 0,5 mm davor nicht
func test_an_open_face_just_inside_the_map_edge_is_reported() -> void:
	var points := [Vector3(0.0005, 0, 0.3), Vector3(0.0005, 1, 0.3), Vector3(0.0005, 0, 0.7)]
	var bounds := Rect2(0, 0, 1, 1)
	var areas: Array[Rect2] = [bounds]
	var inside := SeamChecker.unmatched_segments(
		[[_mesh(points, [0, 1, 2]), Vector3.ZERO]], areas, bounds, Rect2(0.0005, 0.3, 0, 0.4)
	)
	assert_eq(inside.size(), 3)
	var edge := [Vector3(0, 0, 0.3), Vector3(0, 1, 0.3), Vector3(0, 0, 0.7)]
	var on_edge := SeamChecker.unmatched_segments(
		[[_mesh(edge, [0, 1, 2]), Vector3.ZERO]], areas, bounds, Rect2(0, 0.3, 0, 0.4)
	)
	assert_eq(on_edge, [], "on the map edge itself a lone face may stand")


# Fluss und Pfad auf gleicher Höhe an der gemeinsamen Kante: die Uferwand fällt dort ganz oder
# halb in sich zusammen und darf keine Dreiecke ohne Fläche hinterlassen
func test_shore_walls_where_path_and_river_meet_have_no_empty_triangles() -> void:
	var params := OverworldParams.new()
	params.map_size = 2048
	params.river_width = 80
	params.river_meander = 0
	params.river_x = 981.0 / params.map_size
	params.puddle_count = 0
	params.terrain_color8 = false
	var tile := FarRegionBuild.build(params, Vector3i(0, 2, 1))
	var neighbour := FarRegionBuild.build(params, Vector3i(1, 2, 1))
	var plane: float = tile.area.end.x * params.voxel_size
	assert_eq(_empty_triangles(tile, plane), [], "on the shared plane")
	var edges := []
	for side: Dictionary in [tile, neighbour]:
		for surface: Array in [side.terrain.opaque, side.terrain.water]:
			edges.append_array(SeamChecker.plane_edges(surface, side.origin, plane, true).surface)
	assert_eq(SeamChecker.count_open(edges, 55.01, 55.19), 0, "river and trail tops mate")
	assert_eq(SeamChecker.count_open(edges, tile.area.position.y * 0.05, tile.area.end.y * 0.05), 0)


# Zwei Kacheln derselben Stufe ohne Naht: wo Wasser der einen an Land der anderen grenzt, steht genau
# eine Uferwand in der gemeinsamen Ebene. [Kachel, Nachbarin, river_x]
func test_same_level_tiles_close_the_shore_across_their_border() -> void:
	var pairs := [
		[Vector3i(2, 2, 0), Vector3i(2, 2, 1), 0.5255924392],
		[Vector3i(1, 2, 0), Vector3i(2, 2, 0), X_RIVER],
		[Vector3i(0, 3, 0), Vector3i(1, 3, 0), X_RIVER],
		[Vector3i(3, 1, 0), Vector3i(4, 1, 0), X_RIVER],
		[Vector3i(2, 1, 1), Vector3i(2, 1, 2), STEP_Z_RIVER],
	]
	for pair in pairs:
		var tiles := [_build(pair[0], null, pair[2]), _build(pair[1], null, pair[2])]
		# The shared border without its last coarse cells, whose corners need the tiles beyond.
		var area: Rect2i = tiles[0].area
		var margin := 16
		var line := Rect2(area.end.x, area.position.y + margin, 0, area.size.y - 2 * margin)
		if pair[1].z != pair[0].z:
			line = Rect2(area.position.x + margin, area.end.y, area.size.x - 2 * margin, 0)
		var region := Rect2(line.position * 0.05, line.size * 0.05)
		assert_eq(_unmatched_among(tiles, region), [], str(pair))
		assert_true(
			_has_water_on(tiles, region.grow(0.0001)), "the river meets the border %s" % [pair]
		)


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


func _tiles_at_end(case: Array, end: int, joined: bool) -> Array:
	var keys: Array[Vector3i] = []
	for key: Vector3i in [case[0], case[1]]:
		var size := 256 << key.y
		for along in [end / size - 1, end / size]:
			keys.append(
				Vector3i(key.x, key.y, along) if case[2].x != 0 else Vector3i(along, key.y, key.z)
			)
	var tiles := []
	for key in keys:
		var plan := TerrainSeam.plan_for(key, keys, false)
		tiles.append(_build(key, plan if joined or key != keys[1] else null, case[3]))
	return tiles


func _end_column(case: Array, end: float, tiles: Array) -> Array:
	var side: Vector2i = case[2]
	var plane := _plane_metres(_build(case[0], null, case[3]).area, side)
	var column := Vector2(plane, end) if side.x != 0 else Vector2(end, plane)
	var sources := []
	var areas: Array[Rect2] = []
	for tile: Dictionary in tiles:
		sources.append([tile.terrain.opaque, tile.origin])
		sources.append([tile.terrain.water, tile.origin])
		areas.append(Rect2(Vector2(tile.area.position) * 0.05, Vector2(tile.area.size) * 0.05))
	var bounds := Rect2(Vector2.ZERO, Vector2.ONE * MAP * 0.05)
	return SeamChecker.unmatched_segments(sources, areas, bounds, Rect2(column, Vector2.ZERO))


func _mesh(points: Array, indices: Array) -> Array:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array(points)
	arrays[Mesh.ARRAY_INDEX] = PackedInt32Array(indices)
	var normals := PackedVector3Array()
	normals.resize(points.size())
	arrays[Mesh.ARRAY_NORMAL] = normals
	return arrays


func _unmatched(arrays: Array) -> Array:
	var areas: Array[Rect2] = [Rect2(-10, -10, 20, 20)]
	return SeamChecker.unmatched_segments(
		[[arrays, Vector3.ZERO]], areas, areas[0], Rect2(-0.5, -0.5, 1, 1)
	)


func _unmatched_among(tiles: Array, region: Rect2) -> Array:
	var sources := []
	var areas: Array[Rect2] = []
	for tile: Dictionary in tiles:
		sources.append([tile.terrain.opaque, tile.origin])
		sources.append([tile.terrain.water, tile.origin])
		areas.append(Rect2(Vector2(tile.area.position) * 0.05, Vector2(tile.area.size) * 0.05))
	var bounds := Rect2(Vector2.ZERO, Vector2.ONE * MAP * 0.05)
	return SeamChecker.unmatched_segments(sources, areas, bounds, region)


func _interior_ends() -> Array:
	var ends := []
	for index in CASES.size():
		var case: Array = CASES[index]
		var span := _interval(_build(case[1], null, case[3]).area, case[2])
		for end: float in [span.x, span.y]:
			if end > 0.0 and end < MAP * 0.05:
				ends.append([index, roundi(end / 0.05)])
	return ends


func _has_water_on(tiles: Array, region: Rect2) -> bool:
	for tile: Dictionary in tiles:
		for point: Vector3 in tile.terrain.water[Mesh.ARRAY_VERTEX]:
			if region.has_point(Vector2(point.x + tile.origin.x, point.z + tile.origin.z)):
				return true
	return false


## Triangles of the opaque surface that lie in the plane x = `plane` and have no area.
func _empty_triangles(tile: Dictionary, plane: float) -> Array:
	var vertices: PackedVector3Array = tile.terrain.opaque[Mesh.ARRAY_VERTEX]
	var indices: PackedInt32Array = tile.terrain.opaque[Mesh.ARRAY_INDEX]
	var empty := []
	for first in range(0, indices.size(), 3):
		var corners: Array[Vector3] = []
		for corner in 3:
			corners.append(vertices[indices[first + corner]] + tile.origin)
		if corners.all(func(point: Vector3) -> bool: return absf(point.x - plane) < 0.00001):
			if (corners[1] - corners[0]).cross(corners[2] - corners[0]).length_squared() < 1e-14:
				empty.append(corners)
	return empty
