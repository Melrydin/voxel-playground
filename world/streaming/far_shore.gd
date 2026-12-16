@tool
class_name FarShore
extends RefCounted
## Shore walls of a heightfield tile: one voxel from the water top up to the land bank, facing the
## water. Inside the tile each water cell builds the walls to its land neighbours. Across a border
## to a tile of the same level, the tile on its − side owns the wall, whichever side holds the
## water, as only it has the samples of the neighbour's first cells (its grid ends on them).

const NEIGHBOURS: Array[Vector2i] = [Vector2i.RIGHT, Vector2i.LEFT, Vector2i.DOWN, Vector2i.UP]
const OWN_SIDES: Array[Vector2i] = [Vector2i.RIGHT, Vector2i.DOWN]
## Metres below which a wall end counts as collapsed onto the water top.
const COLLAPSED := 0.000001


static func add_walls(tile: FarRegionBuild.Tile, water: Vector2i, water_y: int) -> void:
	for direction in NEIGHBOURS:
		var land := water + direction
		if not Rect2i(Vector2i.ZERO, tile.cells).has_point(land):
			continue
		var column := tile.get_column(land.x, land.y)
		if tile.liquids[column.y] == 0:
			_add_wall(tile, land, -direction, water_y, column.y)


## Walls on the + sides toward a neighbour of the same level. Sides with a coarser or finer
## neighbour are left to the seam bands, and the map edge has no neighbour.
static func add_border_walls(tile: FarRegionBuild.Tile) -> void:
	for direction in OWN_SIDES:
		var along_z := direction.x != 0
		var end := tile.area.end.x if along_z else tile.area.end.y
		var seam := tile.seam
		if (
			end >= tile.map_size
			or (seam != null and (seam.has_coarser(direction) or seam.has_finer(direction)))
		):
			continue
		for index in tile.cells.y if along_z else tile.cells.x:
			var inside := (
				Vector2i(tile.cells.x - 1, index) if along_z else Vector2i(index, tile.cells.y - 1)
			)
			_add_border_wall(tile, inside, direction)


static func _add_border_wall(
	tile: FarRegionBuild.Tile, inside: Vector2i, direction: Vector2i
) -> void:
	var outside := inside + direction
	var near := tile.get_column(inside.x, inside.y)
	var far := tile.get_column(outside.x, outside.y)
	if tile.liquids[near.y] == tile.liquids[far.y]:
		return
	if tile.liquids[near.y]:
		_add_wall(tile, outside, -direction, near.x, far.y)
	else:
		_add_wall(tile, inside, direction, far.x, near.y)


## The wall on the side of the land cell that faces `direction`; the land cell may lie one cell
## beyond the tile's + sides, where the grid still has its vertices.
static func _add_wall(
	tile: FarRegionBuild.Tile, land: Vector2i, direction: Vector2i, water_y: int, id: int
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
	_add_wall_faces(tile, edge, (water_y + 1) * tile.voxel_size, direction, tile.uvs[id])


## The quad between the water top and the land edge. Where the land meets the water top at an end
## (a trail at river height), that end collapses: one triangle remains, or none at both ends.
static func _add_wall_faces(
	tile: FarRegionBuild.Tile,
	edge: PackedVector3Array,
	bottom: float,
	direction: Vector2i,
	uv: Vector2
) -> void:
	var points := PackedVector3Array(
		[
			Vector3(edge[0].x, bottom, edge[0].z),
			Vector3(edge[1].x, bottom, edge[1].z),
			edge[1],
			edge[0]
		]
	)
	var open := [absf(edge[0].y - bottom) > COLLAPSED, absf(edge[1].y - bottom) > COLLAPSED]
	if not (open[0] or open[1]):
		return
	var normal := Vector3(direction.x, 0, direction.y)
	var surface := tile.ground
	var first := surface.vertices.size()
	for corner in 4:
		surface.vertices.append(points[corner])
		surface.normals.append(normal)
		surface.colors.append(Color(0.8, 0.8, 0.8))
		surface.uvs.append(uv)
	if open[1]:
		surface.indices.append_array([first, first + 1, first + 2])
	if open[0]:
		surface.indices.append_array([first, first + 2, first + 3])
