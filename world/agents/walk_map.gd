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
var origin: Vector2
var cells_per_side: int
var _blocked := PackedByteArray()
## Metres agents stand at per cell, sampled once from the blueprint.
var _heights := PackedFloat32Array()
## Connected walkable areas per cell (-1 where blocked), worked out on first use.
var _regions := PackedInt32Array()
var _main_region := -1


func _init(cell_size_metres: float, size_metres: float, origin_metres := Vector2.ZERO) -> void:
	origin = origin_metres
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
	var size := params.world_size()
	return from_area(blueprint, placements, bounds, params, Rect2i(0, 0, size, size))


static func from_area(
	blueprint: WorldBlueprint,
	placements: Array[AssetPlacement],
	bounds: Dictionary[StringName, Rect2i],
	params: WorldParams,
	area: Rect2i
) -> WalkMap:
	var origin_metres := Vector2(area.position) * params.voxel_size
	var walk := WalkMap.new(0.5, area.size.x * params.voxel_size, origin_metres)
	walk._sample_ground(blueprint, params)
	for placement in placements:
		walk._block_placement(placement, bounds.get(placement.asset, Rect2i()), params.voxel_size)
	return walk


func is_walkable(point: Vector2) -> bool:
	return _is_walkable_cell(cell_of(point))


func _is_walkable_cell(cell: Vector2i) -> bool:
	if cell.x < 0 or cell.y < 0 or cell.x >= cells_per_side or cell.y >= cells_per_side:
		return false
	return _blocked[cell.y * cells_per_side + cell.x] == 0


## Check every cell the segment enters, including cells it barely clips at a corner.
func is_walkable_segment(from: Vector2, to: Vector2) -> bool:
	var cell := cell_of(from)
	var destination := cell_of(to)
	var movement := to - from
	var step := Vector2i(movement.sign())
	if not _is_walkable_cell(cell):
		return false
	while cell != destination:
		var across := (
			_exit_fraction(from.x, movement.x, cell.x, origin.x) if cell.x != destination.x else INF
		)
		var forward := (
			_exit_fraction(from.y, movement.y, cell.y, origin.y) if cell.y != destination.y else INF
		)
		cell += Vector2i(step.x if across <= forward else 0, step.y if forward <= across else 0)
		if not _is_walkable_cell(cell):
			return false
	return true


func _exit_fraction(start: float, movement: float, cell: int, axis_origin: float) -> float:
	var edge := axis_origin + (cell + int(movement > 0.0)) * cell_metres
	return (edge - start) / movement


## The ground height in metres at point; 0 off the map or where the world did not say.
func height_at(point: Vector2) -> float:
	var cell := cell_of(point)
	if cell.x < 0 or cell.y < 0 or cell.x >= cells_per_side or cell.y >= cells_per_side:
		return 0.0
	return _heights[cell.y * cells_per_side + cell.x]


## Whether point is walkable and joined to the largest walkable area, so a path can reach it
## from the open meadow; the inside of a closed fence is not.
func in_main_region(point: Vector2) -> bool:
	if not is_walkable(point):
		return false
	if _regions.is_empty():
		_label_regions()
	var cell := cell_of(point)
	return _regions[cell.y * cells_per_side + cell.x] == _main_region


func cell_of(point: Vector2) -> Vector2i:
	return Vector2i(((point - origin) / cell_metres).floor())


func cell_center(cell: Vector2i) -> Vector2:
	return origin + (Vector2(cell) + Vector2(0.5, 0.5)) * cell_metres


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
	astar.offset = cell_center(Vector2i.ZERO)
	astar.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	astar.update()
	for index in _blocked.size():
		if _blocked[index] != 0:
			astar.set_point_solid(Vector2i(index % cells_per_side, index / cells_per_side))
	return astar


func _label_regions() -> void:
	_regions.resize(_blocked.size())
	_regions.fill(-1)
	var largest := 0
	var label := 0
	for start in _blocked.size():
		if _blocked[start] == 0 and _regions[start] < 0:
			var size := _flood(start, label)
			if size > largest:
				largest = size
				_main_region = label
			label += 1


## Labels every walkable cell joined to start; returns how many there were.
func _flood(start: int, label: int) -> int:
	var stack := PackedInt32Array([start])
	_regions[start] = label
	var size := 0
	while not stack.is_empty():
		var index := stack[stack.size() - 1]
		stack.resize(stack.size() - 1)
		size += 1
		for next in _neighbours(index):
			if _blocked[next] == 0 and _regions[next] < 0:
				_regions[next] = label
				stack.append(next)
	return size


func _neighbours(index: int) -> PackedInt32Array:
	var result := PackedInt32Array()
	var x := index % cells_per_side
	if x > 0:
		result.append(index - 1)
	if x < cells_per_side - 1:
		result.append(index + 1)
	if index >= cells_per_side:
		result.append(index - cells_per_side)
	if index < _blocked.size() - cells_per_side:
		result.append(index + cells_per_side)
	return result


func _block_where(area: Rect2, blocks: Callable) -> void:
	_regions = PackedInt32Array()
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
