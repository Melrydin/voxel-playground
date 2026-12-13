class_name WalkMap
extends RefCounted
## Where agents may stand, on a grid of square cells: off the river, out of the buildings,
## clear of tree trunks and on the near or far side of the pen's fence, never on it.

const PEN_ASSET := &"sheep_pen"
## Assets blocked over their whole footprint; trees and bushes only block near their trunk.
const SOLID_ASSETS: Array[StringName] = [&"cabin", &"workshop", &"factory_hall"]
const TRUNK_HALF_METRES := 0.5
const FENCE_REACH_METRES := 0.3

var cell_metres: float
var cells_per_side: int
var _blocked := PackedByteArray()
## Metres agents stand at per cell, sampled once from the blueprint.
var _heights := PackedFloat32Array()


func _init(cell_size_metres: float, size_metres: float) -> void:
	cell_metres = cell_size_metres
	cells_per_side = ceili(size_metres / cell_size_metres)
	_blocked.resize(cells_per_side * cells_per_side)
	_heights.resize(cells_per_side * cells_per_side)


static func from_world(
	blueprint: WorldBlueprint,
	placements: Array[AssetPlacement],
	bounds: Dictionary[StringName, Rect2i],
	params: WorldParams
) -> WalkMap:
	var walk := WalkMap.new(0.5, params.world_size() * params.voxel_size)
	walk._sample_ground(blueprint, params)
	for placement in placements:
		walk._block_placement(placement, bounds.get(placement.asset, Rect2i()), params.voxel_size)
	return walk


func is_walkable(point: Vector2) -> bool:
	var cell := cell_of(point)
	if point.x < 0.0 or point.y < 0.0 or cell.x >= cells_per_side or cell.y >= cells_per_side:
		return false
	return _blocked[cell.y * cells_per_side + cell.x] == 0


## The ground height in metres at point; 0 off the map or where the world did not say.
func height_at(point: Vector2) -> float:
	var cell := cell_of(point)
	if point.x < 0.0 or point.y < 0.0 or cell.x >= cells_per_side or cell.y >= cells_per_side:
		return 0.0
	return _heights[cell.y * cells_per_side + cell.x]


func cell_of(point: Vector2) -> Vector2i:
	return Vector2i(floori(point.x / cell_metres), floori(point.y / cell_metres))


func cell_center(cell: Vector2i) -> Vector2:
	return (Vector2(cell) + Vector2(0.5, 0.5)) * cell_metres


## Blocks every cell whose centre lies inside area (metres).
func block_rect(area: Rect2) -> void:
	_block_where(area, func(center: Vector2) -> bool: return area.has_point(center))


## Blocks the cells along the edge of area, leaving its inside open.
func block_outline(area: Rect2, reach: float) -> void:
	var inner := area.grow(-reach)
	_block_where(
		area.grow(reach), func(center: Vector2) -> bool: return not inner.has_point(center)
	)


func to_astar() -> AStarGrid2D:
	var astar := AStarGrid2D.new()
	astar.region = Rect2i(0, 0, cells_per_side, cells_per_side)
	astar.cell_size = Vector2(cell_metres, cell_metres)
	astar.offset = Vector2(cell_metres, cell_metres) * 0.5
	astar.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	astar.update()
	for index in _blocked.size():
		if _blocked[index] != 0:
			astar.set_point_solid(Vector2i(index % cells_per_side, index / cells_per_side))
	return astar


func _block_where(area: Rect2, blocks: Callable) -> void:
	var low := cell_of(area.position).maxi(0)
	var high := cell_of(area.end).mini(cells_per_side - 1)
	for cell_z in range(low.y, high.y + 1):
		for cell_x in range(low.x, high.x + 1):
			var cell := Vector2i(cell_x, cell_z)
			if blocks.call(cell_center(cell)):
				_blocked[cell_z * cells_per_side + cell_x] = 1


func _sample_ground(blueprint: WorldBlueprint, params: WorldParams) -> void:
	for index in _blocked.size():
		var center := cell_center(Vector2i(index % cells_per_side, index / cells_per_side))
		var voxel := Vector2i((center / params.voxel_size).floor())
		if not blueprint.is_walkable_ground(voxel.x, voxel.y):
			_blocked[index] = 1
		var height := blueprint.ground_height(voxel.x, voxel.y)
		_heights[index] = (height if height > 0 else params.ground_y) * params.voxel_size


func _block_placement(placement: AssetPlacement, footprint: Rect2i, voxel_size: float) -> void:
	var pivot := Vector2(placement.position.x, placement.position.z) * voxel_size
	if placement.asset == PEN_ASSET:
		var fence := turned_rect(footprint, placement.quarter_turns, pivot, voxel_size)
		block_outline(fence, FENCE_REACH_METRES)
	elif SOLID_ASSETS.has(placement.asset):
		block_rect(turned_rect(footprint, placement.quarter_turns, pivot, voxel_size))
	else:
		var trunk := Vector2(TRUNK_HALF_METRES, TRUNK_HALF_METRES)
		block_rect(Rect2(pivot - trunk, trunk * 2.0))


## The footprint (voxels, around the pivot) turned like the generator turns the instance, in
## metres on the map.
static func turned_rect(
	footprint: Rect2i, quarter_turns: int, pivot: Vector2, voxel_size: float
) -> Rect2:
	var basis := Basis(Vector3.UP, quarter_turns * PI / 2.0)
	var corners: Array[Vector2] = [
		Vector2(footprint.position),
		Vector2(footprint.end),
		Vector2(footprint.position.x, footprint.end.y),
		Vector2(footprint.end.x, footprint.position.y),
	]
	var turned := Rect2(_turn(corners[0], basis), Vector2.ZERO)
	for corner in corners:
		turned = turned.expand(_turn(corner, basis))
	return Rect2(pivot + turned.position * voxel_size, turned.size * voxel_size)


static func _turn(corner: Vector2, basis: Basis) -> Vector2:
	var point := basis * Vector3(corner.x, 0.0, corner.y)
	return Vector2(point.x, point.z)
