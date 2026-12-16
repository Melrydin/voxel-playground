@tool
class_name FarShore
extends RefCounted
## Shore walls of a heightfield tile: one voxel from the water top up to the land bank, facing the
## water. Inside the tile each water cell builds the walls to its land neighbours. Across a border
## to a tile of the same level, the tile on its − side owns the wall, whichever side holds the
## water, as only it has the samples of the neighbour's first cells (its grid ends on them).

const NEIGHBOURS: Array[Vector2i] = [Vector2i.RIGHT, Vector2i.LEFT, Vector2i.DOWN, Vector2i.UP]
const OWN_SIDES: Array[Vector2i] = [Vector2i.RIGHT, Vector2i.DOWN]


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
	var bottom := (water_y + 1) * tile.voxel_size
	var points := PackedVector3Array(
		[
			Vector3(edge[0].x, bottom, edge[0].z),
			Vector3(edge[1].x, bottom, edge[1].z),
			edge[1],
			edge[0]
		]
	)
	var color := Color(0.8, 0.8, 0.8)
	var colors := PackedColorArray([color, color, color, color])
	tile.ground.add_corners(
		points, Vector3(direction.x, 0, direction.y), colors, tile.uvs[id], false
	)
