@tool
class_name FarSurface
extends RefCounted
## Samples the highest ground or water voxel without allocating a VoxelGrid.

## Number of in-map world columns queried, including repeats requested by the caller.
var layout_queries := 0

var _context: OverworldTerrain.OverworldContext
var _rows: Dictionary[int, Vector3] = {}
var _puddles: Dictionary[int, Array] = {}
var _stones: Dictionary[int, Array] = {}


class Feature:
	var centre: Vector2i
	var bounds: Rect2i
	var radii: Vector2
	var radius: int


static func stride_voxels(level: int) -> int:
	return 1 << level


## Single-column test helper. Reuse a FarSurface and call sample_column in loops.
## Voxel y (the upper face is at y + 1) and material ID. ID zero marks points outside the map.
static func sample(params: OverworldParams, x: int, z: int) -> Vector2i:
	var sampler := FarSurface.new(params, DefaultPalette.build(), Rect2i(x, z, 1, 1))
	return sampler.sample_column(x, z)


func _init(params: OverworldParams, palette: VoxelPalette, area: Rect2i) -> void:
	var layout := OverworldLayout.new(params)
	_context = OverworldTerrain.make_column_context(null, palette, params, layout)
	_index_puddles(layout, area)
	_index_stones(layout, area)


func sample_column(x: int, z: int) -> Vector2i:
	var size := _context.layout.params.map_size
	if x < 0 or z < 0 or x >= size or z >= size:
		return Vector2i.ZERO
	layout_queries += 1
	var point := Vector2i(x, z)
	var column := OverworldTerrain.sample_base_column(_context, x, z, _get_row(z))
	if _puddles.has(z):
		column = _sample_puddles(point, column, _puddles[z])
	if _stones.has(z):
		column = _sample_stones(point, column, _stones[z])
	return column


func get_map_size() -> int:
	return _context.layout.params.map_size


func _get_row(z: int) -> Vector3:
	if not _rows.has(z):
		var layout := _context.layout
		_rows[z] = Vector3(layout.river_center(z), layout.path_center(z), layout.path_half_width(z))
	return _rows[z]


func _index_puddles(layout: OverworldLayout, area: Rect2i) -> void:
	var centres := layout.puddle_centres()
	for index in centres.size():
		var feature := Feature.new()
		feature.centre = centres[index]
		feature.radii = OverworldTerrain.get_puddle_radii(index)
		feature.bounds = OverworldTerrain.get_puddle_bounds(feature.centre, feature.radii)
		_index_feature(_puddles, feature, area)


func _index_stones(layout: OverworldLayout, area: Rect2i) -> void:
	for centre in layout.river_stones():
		var feature := Feature.new()
		feature.centre = centre
		feature.radius = OverworldTerrain.get_stone_radius(centre)
		feature.bounds = OverworldTerrain.get_stone_bounds(centre, feature.radius)
		_index_feature(_stones, feature, area)


func _index_feature(rows: Dictionary[int, Array], feature: Feature, area: Rect2i) -> void:
	var clipped := feature.bounds.intersection(area)
	for z in range(clipped.position.y, clipped.end.y):
		if not rows.has(z):
			rows[z] = []
		rows[z].append(feature)


func _sample_puddles(point: Vector2i, column: Vector2i, features: Array) -> Vector2i:
	var trail_y := _context.terrain.params.ground_y - 1 - OverworldTerrain.TRAIL_DEPTH
	if column.x != trail_y:
		return column
	for feature: Feature in features:
		if not feature.bounds.has_point(point):
			continue
		var distance := OverworldTerrain.get_puddle_distance(
			_context, point, feature.centre, feature.radii
		)
		if distance > 1.0 + OverworldTerrain.PUDDLE_MUD_RIM:
			continue
		if not _context.layout.is_on_path(point.x, point.y):
			continue
		if _context.layout.is_river(point.x, point.y):
			continue
		if distance <= 1.0:
			return Vector2i(trail_y - 1, _context.terrain.ids[&"water"])
		column.y = _context.terrain.ids[&"trail_mud"]
	return column


func _sample_stones(point: Vector2i, column: Vector2i, features: Array) -> Vector2i:
	for feature: Feature in features:
		if not feature.bounds.has_point(point):
			continue
		var stone := OverworldTerrain.sample_stone_column(
			_context.terrain, point - feature.centre, point, feature.radius
		)
		# Later stones repaint only the part of an overlapping column that they reach.
		if stone.y != 0 and stone.x >= column.x:
			column = stone
	return column
