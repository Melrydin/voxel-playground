@tool
class_name HallWalls
## Wall shells with brick or half-timber patterns, gable triangles and the openings in them.

const THICKNESS := 4
const PLINTH_HEIGHT := 6
const BRICK_LENGTH := 6
const BRICK_ROW := 3
const POST_SPACING := 30
const BEAM := 4


static func brick_id(context: HallContext, along: int, height: int) -> int:
	if height < PLINTH_HEIGHT:
		return context.id(&"path_stone")
	if height % BRICK_ROW == 0:
		return context.id(&"mortar")
	var row := height / BRICK_ROW
	var position := along + (row % 2) * (BRICK_LENGTH / 2)
	if posmod(position, BRICK_LENGTH) == BRICK_LENGTH - 1:
		return context.id(&"mortar")
	if context.cell_roll(row, floori(position / float(BRICK_LENGTH))) < 30:
		return context.id(&"brick_dark")
	return context.id(&"brick")


## Half-timbering: posts, sill/middle/top beams and St Andrew's crosses in every other field.
static func timber_id(context: HallContext, along: int, height: int, length: int, eave: int) -> int:
	if height < PLINTH_HEIGHT:
		return context.id(&"path_stone")
	var middle := eave / 2
	var is_post := posmod(along, POST_SPACING) < BEAM or along >= length - BEAM
	var is_beam := height < PLINTH_HEIGHT + BEAM or (height >= middle and height < middle + BEAM)
	is_beam = is_beam or (height >= eave - BEAM and height < eave)
	if is_post or is_beam:
		return context.id(&"timber")
	if height < eave and _is_on_cross(along, height, middle, eave):
		return context.id(&"timber")
	return context.id(&"plaster")


static func _is_on_cross(along: int, height: int, middle: int, eave: int) -> bool:
	var field_x := along / POST_SPACING
	var upper := height >= middle
	if (field_x + int(upper)) % 2 != 0:
		return false
	var bottom := middle + BEAM if upper else PLINTH_HEIGHT + BEAM
	var top := eave - BEAM if upper else middle
	var u := float(posmod(along, POST_SPACING) - BEAM) / float(POST_SPACING - BEAM)
	var v := float(height - bottom) / float(maxi(top - bottom, 1))
	var width := 2.5 / float(POST_SPACING - BEAM)
	return absf(u - v) < width or absf(u - (1.0 - v)) < width


static func fill_wall(
	context: HallContext, frame: WallFrame, length: int, height: int, pattern: Callable
) -> void:
	for along in length:
		for y in height:
			var id: int = pattern.call(along, y)
			for depth in THICKNESS:
				context.grid.set_voxel(context.origin + frame.at(along, depth, y), id)


## Fills the triangle between eave and roof; matches HallRoofs.roof_top for the same slope.
static func fill_gable(
	context: HallContext, frame: WallFrame, length: int, eave: int, slope: float, pattern: Callable
) -> void:
	for along in length:
		var top := eave + floori(mini(along, length - 1 - along) * slope)
		for y in range(eave, top):
			var id: int = pattern.call(along, y)
			for depth in THICKNESS:
				context.grid.set_voxel(context.origin + frame.at(along, depth, y), id)


## Window with frame, mullion cross and glowing glass, set two voxels back into the wall.
static func add_window(
	context: HallContext, frame: WallFrame, center: int, bottom: int, size: Vector2i
) -> void:
	var left := center - size.x / 2
	for along in range(left, left + size.x):
		for y in range(bottom, bottom + size.y):
			var local_x := along - left
			var local_y := y - bottom
			var is_frame := (
				local_x < 2 or local_x >= size.x - 2 or local_y < 2 or local_y >= size.y - 2
			)
			is_frame = is_frame or absi(local_x * 2 - size.x) < 2 or absi(local_y * 2 - size.y) < 2
			var id := context.id(&"window_frame") if is_frame else context.id(&"window_glow")
			_set_recessed(context, frame, along, y, id)


## Door leaves of vertical planks with a timber batten every 8 voxels.
static func add_door(
	context: HallContext, frame: WallFrame, center: int, bottom: int, size: Vector2i
) -> void:
	var left := center - size.x / 2
	for along in range(left, left + size.x):
		var is_batten := posmod(along, 8) == 0 or along == center
		var id := context.id(&"timber") if is_batten else context.id(&"wood_door")
		for y in range(bottom, bottom + size.y):
			_set_recessed(context, frame, along, y, id)


static func _set_recessed(
	context: HallContext, frame: WallFrame, along: int, height: int, id: int
) -> void:
	context.grid.set_voxel(context.origin + frame.at(along, 0, height), 0)
	context.grid.set_voxel(context.origin + frame.at(along, 1, height), 0)
	context.grid.set_voxel(context.origin + frame.at(along, 2, height), id)
	context.grid.set_voxel(context.origin + frame.at(along, 3, height), id)
