@tool
class_name HallRoofs
## Slate gable roofs with moss, the chimney and the dormer.

const SHINGLE_LENGTH := 6
const SHINGLE_ROW := 3


class RoofSpec:
	var start: Vector3i
	var ridge_direction: Vector3i
	var cross_direction: Vector3i
	var ridge_length: int
	var cross_length: int
	var eave: int
	var slope: float
	var overhang: int
	var tile: StringName = &"slate"
	var dark_tile: StringName = &"slate_dark"
	var tile_edge: StringName

	func _init(
		corner: Vector3i,
		ridge: Vector3i,
		cross: Vector3i,
		size: Vector2i,
		eave_height: int,
		roof_slope: float
	) -> void:
		start = corner
		ridge_direction = ridge
		cross_direction = cross
		ridge_length = size.x
		cross_length = size.y
		eave = eave_height
		slope = roof_slope
		overhang = 8


static func roof_top(spec: RoofSpec, cross: int) -> int:
	return spec.eave + floori(mini(cross, spec.cross_length - 1 - cross) * spec.slope)


static func build_gable_roof(context: HallContext, spec: RoofSpec) -> void:
	var thickness := 3 + ceili(spec.slope)
	for ridge in range(-spec.overhang, spec.ridge_length + spec.overhang):
		for cross in range(-spec.overhang, spec.cross_length + spec.overhang):
			var top := roof_top(spec, cross)
			var base := spec.start + spec.ridge_direction * ridge + spec.cross_direction * cross
			var shingle := _shingle_id(context, ridge, cross, spec)
			for layer in thickness:
				context.grid.set_voxel(context.origin + base + Vector3i(0, top - layer, 0), shingle)
			_add_moss(context, context.origin + base + Vector3i(0, top, 0))


static func _shingle_id(context: HallContext, ridge: int, cross: int, spec: RoofSpec) -> int:
	var distance := mini(cross, spec.cross_length - 1 - cross) + spec.overhang
	var row := distance / SHINGLE_ROW
	var shingle := floori((ridge + (row % 2) * (SHINGLE_LENGTH / 2)) / float(SHINGLE_LENGTH))
	var roll := context.cell_roll(row * 7 + int(cross < 0), shingle)
	if spec.tile_edge != &"" and distance % SHINGLE_ROW == 0 and roll >= 30:
		return context.id(spec.tile_edge)
	return context.id(spec.dark_tile if roll < 30 else spec.tile)


static func _add_moss(context: HallContext, top: Vector3i) -> void:
	var threshold := 1.0 - context.moss_density
	var value := (context.moss_noise.get_noise_2d(top.x, top.z) + 1.0) * 0.5
	if value <= threshold:
		return
	var id := context.id(&"moss_light") if value < threshold + 0.03 else context.id(&"moss")
	context.grid.set_voxel(top, id)
	if value > threshold + 0.08 and context.cell_roll(top.x, top.z) < 35:
		context.grid.set_voxel(top + Vector3i.UP, context.id(&"moss"))


## Square brick chimney with a dark collar; `top` is the first empty layer above it.
static func build_chimney(context: HallContext, center: Vector2i, bottom: int, top: int) -> void:
	for x in range(center.x - 12, center.x + 12):
		for z in range(center.y - 12, center.y + 12):
			for y in range(bottom, top):
				var id := HallWalls.brick_id(context, x + z, y)
				context.grid.set_voxel(context.origin + Vector3i(x, y, z), id)
	var collar := context.id(&"brick_dark")
	var low := Vector3i(center.x - 13, top - 8, center.y - 13)
	context.grid.fill_box(
		context.origin + low,
		context.origin + Vector3i(center.x + 12, top - 5, center.y + 12),
		collar
	)
	var soot_low := Vector3i(center.x - 8, top - 1, center.y - 8)
	var soot_high := Vector3i(center.x + 7, top - 1, center.y + 7)
	context.grid.fill_box(
		context.origin + soot_low, context.origin + soot_high, context.id(&"dirt_dark")
	)


## Half-timbered dormer on the front slope of the main roof, with its own small gable roof.
static func build_dormer(
	context: HallContext, left: int, front: int, width: int, height: int
) -> void:
	var eave := 100
	var depth := 32
	var face := WallFrame.new(Vector3i(left, 0, front - 1), Vector3i(1, 0, 0), Vector3i(0, 0, -1))
	var low := context.origin + Vector3i(left, eave, front - depth)
	context.grid.fill_box(
		low,
		context.origin + Vector3i(left + width - 1, eave + height - 1, front - 1),
		context.id(&"plaster")
	)
	var pattern := func(along: int, y: int) -> int:
		return _dormer_face_id(context, along, y - eave, width, height)
	for along in width:
		for y in range(eave, eave + height):
			context.grid.set_voxel(context.origin + face.at(along, 0, y), pattern.call(along, y))
	HallWalls.add_window(context, face, width / 2, eave + 10, Vector2i(16, 18))
	var size := Vector2i(depth + 4, width)
	var spec := RoofSpec.new(
		Vector3i(left, 0, front - depth - 2),
		Vector3i(0, 0, 1),
		Vector3i(1, 0, 0),
		size,
		eave + height,
		1.0
	)
	spec.overhang = 3
	build_gable_roof(context, spec)


static func _dormer_face_id(
	context: HallContext, along: int, y: int, width: int, height: int
) -> int:
	if along < 3 or along >= width - 3 or y < 3 or y >= height - 3:
		return context.id(&"timber")
	return context.id(&"plaster")
