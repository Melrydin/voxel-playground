@tool
class_name FarRegionBuild
extends RefCounted
## Worker-side arrays for a terrain tile, in metres relative to its world origin.

const NEIGHBOURS: Array[Vector2i] = [Vector2i.RIGHT, Vector2i.LEFT, Vector2i.DOWN, Vector2i.UP]


class Tile:
	var area: Rect2i
	var stride: int
	var cells: Vector2i
	var side: int
	var voxel_size: float
	var color8: bool
	var columns: Array[Vector2i] = []
	var edges: Dictionary[Vector2i, Vector2i] = {}
	var seam: TerrainSeam.Plan
	var borders: Array[TerrainSeam.Border] = []
	var liquids := PackedByteArray()
	var uvs := PackedVector2Array()
	var ground := VoxelMeshArrays.SurfaceBuilder.new()
	var water := VoxelMeshArrays.SurfaceBuilder.new()

	func get_column(x: int, z: int) -> Vector2i:
		return columns[z * side + x]

	func get_x(x: int) -> float:
		return mini(x * stride, area.size.x) * voxel_size

	func get_z(z: int) -> float:
		return mini(z * stride, area.size.y) * voxel_size


## `seam` names the sides that meet a coarser tile; without it the tile is built as before.
static func build(
	params: OverworldParams, key: Vector3i, seam: TerrainSeam.Plan = null
) -> Dictionary:
	var result := _make_result(params, key)
	if not result.area.has_area():
		return result
	var palette := DefaultPalette.build()
	if key.y == 0:
		result.terrain = RegionBuild.build_base_tile(params, palette, key).terrain
		result.terrain = FineSeam.join(params, palette, result.area, seam, result.terrain)
	else:
		_build_coarse(params, key.y, palette, result, seam)
	return result


static func _make_result(params: OverworldParams, key: Vector3i) -> Dictionary:
	var edge := TerrainRings.BASE_TILE_VOXELS << key.y
	var area := Rect2i(Vector2i(key.x, key.z) * edge, Vector2i.ONE * edge)
	return {
		"key": key,
		"origin": Vector3(area.position.x, 0, area.position.y) * params.voxel_size,
		"area": area.intersection(Rect2i(0, 0, params.map_size, params.map_size)),
		"terrain": {"opaque": [], "emissive": [], "water": []},
		"main_samples": 0,
		"edge_samples": 0,
		"layout_queries": 0,
		"edge_columns": {},
	}


static func _build_coarse(
	params: OverworldParams,
	level: int,
	palette: VoxelPalette,
	result: Dictionary,
	seam: TerrainSeam.Plan
) -> void:
	var tile := _make_tile(params, level, palette, result.area)
	tile.seam = seam
	var reach := tile.stride * (1 if seam == null else 2)
	var sampler := FarSurface.new(params, palette, tile.area.grow(reach))
	_sample_main(tile, sampler, level)
	result.main_samples = sampler.layout_queries
	_prepare_borders(tile, sampler)
	if level == 1:
		_sample_step_edges(tile, sampler)
		_build_steps(tile)
	else:
		_sample_midpoints(tile, sampler)
		_build_heightfield(tile)
	_store_result(tile, sampler, result)


static func _store_result(tile: Tile, sampler: FarSurface, result: Dictionary) -> void:
	for border in tile.borders:
		TerrainSeam.add_bands(border)
	result.layout_queries = sampler.layout_queries
	result.edge_samples = sampler.layout_queries - result.main_samples
	result.edge_columns = tile.edges
	if not tile.ground.indices.is_empty():
		result.terrain.opaque = tile.ground.to_arrays()
	result.terrain.water = tile.water.to_arrays()
	if tile.color8:
		result.terrain = TerrainAttributes.convert_all(result.terrain)


static func _make_tile(
	params: OverworldParams, level: int, palette: VoxelPalette, area: Rect2i
) -> Tile:
	var tile := Tile.new()
	tile.area = area
	tile.stride = FarSurface.stride_voxels(level)
	tile.cells = Vector2i((Vector2(area.size) / tile.stride).ceil())
	tile.voxel_size = params.voxel_size
	tile.color8 = params.uses_color8_terrain()
	tile.liquids.resize(palette.materials.size() + 1)
	tile.uvs.resize(palette.materials.size() + 1)
	for id in range(1, tile.uvs.size()):
		var material := palette.get_def(id)
		tile.uvs[id] = Vector2(material.variation, palette.color_id_of(id))
		tile.liquids[id] = int(material.liquid)
	return tile


static func _sample_main(tile: Tile, sampler: FarSurface, level: int) -> void:
	var dimensions := tile.cells
	if level >= 2:
		dimensions += Vector2i.ONE
	tile.side = dimensions.x
	tile.columns.resize(dimensions.x * dimensions.y)
	var map_last := sampler.get_map_size() - 1
	for z in dimensions.y:
		var world_z := tile.area.position.y + mini(z * tile.stride, tile.area.size.y)
		for x in dimensions.x:
			var world_x := tile.area.position.x + mini(x * tile.stride, tile.area.size.x)
			tile.columns[z * tile.side + x] = sampler.sample_column(
				mini(world_x, map_last), mini(world_z, map_last)
			)


static func _prepare_borders(tile: Tile, sampler: FarSurface) -> void:
	if tile.seam == null:
		return
	for direction in tile.seam.coarser:
		var border := _make_border(tile, direction)
		TerrainSeam.sample_coarse(border, sampler, tile.area, tile.stride * 2)
		tile.borders.append(border)


static func _make_border(tile: Tile, direction: Vector2i) -> TerrainSeam.Border:
	var border := TerrainSeam.Border.new()
	border.direction = direction
	border.ground = tile.ground
	border.water = tile.water
	border.liquids = tile.liquids
	border.uvs = tile.uvs
	border.voxel_size = tile.voxel_size
	border.cover_depth = tile.stride
	border.lower = tile.seam.lower
	border.plane = _get_border_plane(tile, direction)
	_fill_border(tile, border)
	return border


static func _fill_border(tile: Tile, border: TerrainSeam.Border) -> void:
	var direction := border.direction
	var along_x := direction.y != 0
	var count := tile.cells.x if along_x else tile.cells.y
	for index in count + 1:
		border.along.append(tile.get_x(index) if along_x else tile.get_z(index))
	for index in count:
		var cell := _get_border_cell(tile, direction, index)
		border.cell_columns.append(tile.get_column(cell.x, cell.y))
		if tile.stride > 2:
			border.vertex_indices.append(_get_border_vertex(tile, direction, cell))
	if tile.stride > 2:
		_add_border_heights(tile, border)


static func _get_border_plane(tile: Tile, direction: Vector2i) -> float:
	match direction:
		Vector2i.RIGHT:
			return tile.get_x(tile.cells.x)
		Vector2i.DOWN:
			return tile.get_z(tile.cells.y)
	return 0.0


static func _get_border_cell(tile: Tile, direction: Vector2i, index: int) -> Vector2i:
	match direction:
		Vector2i.RIGHT:
			return Vector2i(tile.cells.x - 1, index)
		Vector2i.DOWN:
			return Vector2i(index, tile.cells.y - 1)
		Vector2i.LEFT:
			return Vector2i(0, index)
	return Vector2i(index, 0)


## The grid vertex on the border line at the cell's start along the border.
static func _get_border_vertex(tile: Tile, direction: Vector2i, cell: Vector2i) -> int:
	var corner := cell
	match direction:
		Vector2i.RIGHT:
			corner += Vector2i.RIGHT
		Vector2i.DOWN:
			corner += Vector2i.DOWN
	return corner.y * tile.side + corner.x


## Border vertex heights; the grid has one more vertex than cells along the border.
static func _add_border_heights(tile: Tile, border: TerrainSeam.Border) -> void:
	var count := border.cell_columns.size()
	for index in count:
		var column := tile.columns[border.vertex_indices[index]]
		border.vertex_heights.append(column.x + 1 + tile.liquids[column.y])
	var last := border.vertex_indices[count - 1]
	var step := 1 if border.direction.y != 0 else tile.side
	border.vertex_indices.append(last + step)
	var column := tile.columns[last + step]
	border.vertex_heights.append(column.x + 1 + tile.liquids[column.y])


static func _sample_step_edges(tile: Tile, sampler: FarSurface) -> void:
	var start := tile.area.position
	var end := tile.area.end
	for x in range(start.x, end.x, tile.stride):
		_sample_edge(tile, sampler, Vector2i(x, start.y - tile.stride))
		_sample_edge(tile, sampler, Vector2i(x, end.y))
	for z in range(start.y, end.y, tile.stride):
		_sample_edge(tile, sampler, Vector2i(start.x - tile.stride, z))
		_sample_edge(tile, sampler, Vector2i(end.x, z))


## Points halfway between grid vertices for the next, finer ring to meet on this border.
static func _sample_midpoints(tile: Tile, sampler: FarSurface) -> void:
	var start := tile.area.position
	var end := tile.area.end
	var half := tile.stride >> 1
	for x in range(start.x + half, end.x, tile.stride):
		_sample_edge(tile, sampler, Vector2i(x, start.y))
		_sample_edge(tile, sampler, Vector2i(x, end.y))
	for z in range(start.y + half, end.y, tile.stride):
		_sample_edge(tile, sampler, Vector2i(start.x, z))
		_sample_edge(tile, sampler, Vector2i(end.x, z))


static func _sample_edge(tile: Tile, sampler: FarSurface, point: Vector2i) -> void:
	if tile.edges.has(point):
		return
	var last := sampler.get_map_size() - 1
	var probe := point
	if tile.stride > 2:
		probe = point.clamp(Vector2i.ZERO, Vector2i(last, last))
	var column := sampler.sample_column(probe.x, probe.y)
	if column.y != 0:
		tile.edges[point] = column


static func _build_steps(tile: Tile) -> void:
	for z in tile.cells.y:
		_add_row_tops(tile, z)
		_add_row_walls(tile, z)


static func _add_row_tops(tile: Tile, z: int) -> void:
	var first := 0
	var column := tile.get_column(first, z)
	for x in range(1, tile.cells.x):
		var next := tile.get_column(x, z)
		if next != column:
			_add_top(tile, first, x, z, column)
			first = x
			column = next
	_add_top(tile, first, tile.cells.x, z, column)


static func _add_top(tile: Tile, left: int, right: int, z: int, column: Vector2i) -> void:
	var y := (column.x + 1) * tile.voxel_size
	var near := tile.get_z(z)
	var far := tile.get_z(z + 1)
	var x0 := tile.get_x(left)
	var x1 := tile.get_x(right)
	var points := PackedVector3Array(
		[Vector3(x0, y, near), Vector3(x1, y, near), Vector3(x1, y, far), Vector3(x0, y, far)]
	)
	var surface := tile.water if tile.liquids[column.y] else tile.ground
	_add_quad(surface, points, Vector3.UP, 1.0, tile.uvs[column.y])


static func _add_row_walls(tile: Tile, z: int) -> void:
	for x in tile.cells.x:
		var cell := Vector2i(x, z)
		var column := tile.get_column(x, z)
		_add_step_between(tile, cell, Vector2i.RIGHT, column)
		_add_step_between(tile, cell, Vector2i.DOWN, column)
		if x == 0:
			_add_step_between(tile, cell, Vector2i.LEFT, column)
		if z == 0:
			_add_step_between(tile, cell, Vector2i.UP, column)


static func _add_step_between(
	tile: Tile, cell: Vector2i, direction: Vector2i, column: Vector2i
) -> void:
	var neighbour := cell + direction
	if Rect2i(Vector2i.ZERO, tile.cells).has_point(neighbour):
		var other := tile.get_column(neighbour.x, neighbour.y)
		if column.x > other.x:
			_add_step_wall(tile, cell, direction, column, other.x)
		elif column.x < other.x:
			_add_step_wall(tile, neighbour, -direction, other, column.x)
	elif (
		tile.seam == null
		or not (tile.seam.has_coarser(direction) or tile.seam.has_finer(direction))
	):
		var point := (tile.area.position + neighbour * tile.stride).min(tile.area.end)
		var other: Vector2i = tile.edges.get(point, Vector2i.ZERO)
		if other.y != 0 and column.x > other.x:
			_add_step_wall(tile, cell, direction, column, other.x)


static func _add_step_wall(
	tile: Tile, cell: Vector2i, direction: Vector2i, column: Vector2i, lower: int
) -> void:
	var top := (column.x + 1) * tile.voxel_size
	var bottom := (lower + 1) * tile.voxel_size
	var edge := _get_edge_vertices(tile, cell, direction)
	var first: Vector3 = edge[0]
	var second: Vector3 = edge[1]
	var points := PackedVector3Array(
		[
			Vector3(first.x, bottom, first.z),
			Vector3(second.x, bottom, second.z),
			Vector3(second.x, top, second.z),
			Vector3(first.x, top, first.z)
		]
	)
	var normal := Vector3(direction.x, 0, direction.y)
	var liquid := tile.liquids[column.y] == 1
	var surface := tile.water if liquid else tile.ground
	var shade := 1.0 if liquid else (0.82 if direction.x != 0 else 0.72)
	_add_quad(surface, points, normal, shade, tile.uvs[column.y])


static func _get_edge_vertices(
	tile: Tile, cell: Vector2i, direction: Vector2i
) -> PackedVector3Array:
	var x0 := tile.get_x(cell.x)
	var x1 := tile.get_x(cell.x + 1)
	var z0 := tile.get_z(cell.y)
	var z1 := tile.get_z(cell.y + 1)
	match direction:
		Vector2i.RIGHT:
			return PackedVector3Array([Vector3(x1, 0, z0), Vector3(x1, 0, z1)])
		Vector2i.LEFT:
			return PackedVector3Array([Vector3(x0, 0, z1), Vector3(x0, 0, z0)])
		Vector2i.DOWN:
			return PackedVector3Array([Vector3(x1, 0, z1), Vector3(x0, 0, z1)])
		_:
			return PackedVector3Array([Vector3(x0, 0, z0), Vector3(x1, 0, z0)])


static func _add_quad(
	surface: VoxelMeshArrays.SurfaceBuilder,
	points: PackedVector3Array,
	normal: Vector3,
	shade: float,
	uv: Vector2
) -> void:
	var color := Color(shade, shade, shade)
	surface.add_corners(points, normal, PackedColorArray([color, color, color, color]), uv, false)


static func _build_heightfield(tile: Tile) -> void:
	_add_grid_vertices(tile)
	for border in tile.borders:
		TerrainSeam.snap_vertices(border)
	for z in tile.cells.y:
		_add_heightfield_row(tile, z)


static func _add_grid_vertices(tile: Tile) -> void:
	for z in tile.cells.y + 1:
		var local_z := tile.get_z(z)
		for x in tile.side:
			var column := tile.get_column(x, z)
			# At water samples, the land bank rises one voxel above the separate water top.
			var height := column.x + 1 + tile.liquids[column.y]
			var point := Vector3(tile.get_x(x), height * tile.voxel_size, local_z)
			_add_land_vertex(tile, point, column.y)


static func _add_land_vertex(tile: Tile, point: Vector3, id: int) -> int:
	var surface := tile.ground
	var index := surface.vertices.size()
	surface.vertices.append(point)
	surface.normals.append(Vector3.UP)
	surface.colors.append(Color.WHITE)
	surface.uvs.append(tile.uvs[id])
	return index


static func _add_heightfield_row(tile: Tile, z: int) -> void:
	var x := 0
	while x < tile.cells.x:
		var column := tile.get_column(x, z)
		if tile.liquids[column.y]:
			x = _add_water_run(tile, x, z, column)
		else:
			_add_land_cell(tile, z * tile.side + x, column.y)
			x += 1


static func _add_water_run(tile: Tile, first: int, z: int, column: Vector2i) -> int:
	var end := first + 1
	while end < tile.cells.x and tile.get_column(end, z) == column:
		end += 1
	_add_top(tile, first, end, z, column)
	for x in range(first, end):
		_add_shore_walls(tile, Vector2i(x, z), column.x)
	return end


static func _add_shore_walls(tile: Tile, water: Vector2i, water_y: int) -> void:
	for direction in NEIGHBOURS:
		var land := water + direction
		if not Rect2i(Vector2i.ZERO, tile.cells).has_point(land):
			continue
		var column := tile.get_column(land.x, land.y)
		if tile.liquids[column.y] == 0:
			_add_shore_wall(tile, land, -direction, water_y, column.y)


static func _add_shore_wall(
	tile: Tile, land: Vector2i, direction: Vector2i, water_y: int, id: int
) -> void:
	var first := land.y * tile.side + land.x
	var last := first + tile.side + 1
	var vertices := tile.ground.vertices
	var edge: PackedVector3Array
	match direction:
		Vector2i.RIGHT:
			edge = PackedVector3Array([vertices[first + 1], vertices[last]])
		Vector2i.LEFT:
			edge = PackedVector3Array([vertices[last - 1], vertices[first]])
		Vector2i.DOWN:
			edge = PackedVector3Array([vertices[last], vertices[last - 1]])
		_:
			edge = PackedVector3Array([vertices[first], vertices[first + 1]])
	var bottom := (water_y + 1) * tile.voxel_size
	var points := PackedVector3Array(
		[
			Vector3(edge[0].x, bottom, edge[0].z),
			Vector3(edge[1].x, bottom, edge[1].z),
			edge[1],
			edge[0]
		]
	)
	var normal := Vector3(direction.x, 0, direction.y)
	_add_quad(tile.ground, points, normal, 0.8, tile.uvs[id])


static func _add_land_cell(tile: Tile, first: int, id: int) -> void:
	var right := first + 1
	var below := first + tile.side
	var diagonal := below + 1
	# Both triangles start at the cell's material vertex for the color8 shader's flat varying.
	# In UV mode the shader interpolates, so give mismatched corners the cell's UV instead.
	if not tile.color8:
		right = _get_uv_vertex(tile, right, id)
		diagonal = _get_uv_vertex(tile, diagonal, id)
		below = _get_uv_vertex(tile, below, id)
	tile.ground.indices.append_array([first, right, diagonal, first, diagonal, below])


static func _get_uv_vertex(tile: Tile, index: int, id: int) -> int:
	if tile.columns[index].y == id:
		return index
	return _add_land_vertex(tile, tile.ground.vertices[index], id)
