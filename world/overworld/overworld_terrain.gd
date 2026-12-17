@tool
class_name OverworldTerrain
## The overworld ground in ref3's colours: TerrainBuilder's meadow, green shade under the edge
## forest (ref3 has no bare earth), a river
## sunk one voxel below the meadow with stones poking out, and the footpath with puddles sunk
## into it. The ground is two voxels thick and has no side walls; the edge forest hides the end.

const STONES: Array[StringName] = [&"river_stone", &"river_stone_dark"]
const TRAIL_DEPTH := 1
const PUDDLE_WIDTH := Vector2(4.5, 9.0)
const PUDDLE_LENGTH := Vector2(8.0, 18.0)
const PUDDLE_WOBBLE := 0.32
const PUDDLE_MUD_RIM := 0.26
const STONE_RADIUS := Vector2i(3, 6)
const STONE_DOME := 3
## WorldHash salts; TerrainBuilder keeps 1..7.
const SALT_DEEP := 11
const SALT_EDGE := 12
const SALT_PEBBLE := 13
const SALT_STONE := 14


class OverworldContext:
	var terrain: TerrainBuilder.TerrainContext
	var layout: OverworldLayout
	var river_centres := PackedFloat32Array()
	var path_centres := PackedFloat32Array()
	var path_half_widths := PackedFloat32Array()
	var path_start: int
	## The first z the per-row arrays hold; they cover only the area being built.
	var first_z: int
	var wobble := FastNoiseLite.new()
	var area: Rect2i


static func build(
	grid: VoxelGrid, palette: VoxelPalette, params: OverworldParams, layout: OverworldLayout
) -> void:
	build_region(grid, palette, params, layout, Rect2i(0, 0, params.map_size, params.map_size))


## Only the columns inside area; a region built alone matches the same columns of a full build.
static func build_region(
	grid: VoxelGrid,
	palette: VoxelPalette,
	params: OverworldParams,
	layout: OverworldLayout,
	area: Rect2i
) -> void:
	area = area.intersection(Rect2i(0, 0, params.map_size, params.map_size))
	if not area.has_area():
		return
	var context := _make_context(grid, palette, params, layout, area)
	_build_columns(context)
	var puddles := layout.puddle_centres()
	for index in puddles.size():
		_sink_puddle(context, puddles[index], index)
	for stone in layout.river_stones():
		_add_stone(context, stone)


static func _build_columns(context: OverworldContext) -> void:
	var grid := context.terrain.grid
	# On a populated grid the script writes into the existing chunks, preserving other voxels.
	if (
		grid.chunk_keys().is_empty()
		and VoxelMesher.is_native_enabled()
		and NativeExtension.has_native_method(VoxelMesher.NATIVE_CLASS, &"build_overworld_columns")
	):
		var chunks := _build_native_columns(context)
		if not chunks.is_empty():
			for key: Vector3i in chunks:
				grid.set_chunk(key, chunks[key])
			return
	var area := context.area
	for z in range(area.position.y, area.end.y):
		for x in range(area.position.x, area.end.x):
			_build_column(context, x, z)


static func _build_native_columns(context: OverworldContext) -> Dictionary:
	var terrain := context.terrain
	var layout := context.layout
	var noises := layout.get_column_noises()
	noises["patches"] = terrain.patches
	noises["speckle"] = terrain.speckle
	noises["wobble"] = context.wobble
	var settings := {
		"seed": terrain.params.world_seed,
		"ground_y": terrain.params.ground_y,
		"map_size": layout.params.map_size,
		"path_start": context.path_start,
		"river_width": layout.params.river_width,
		"forest_band": layout.params.forest_band,
		"flower_density": terrain.params.flower_density,
		"tuft_density": terrain.params.grass_tuft_density,
	}
	var tables := {
		"ids": terrain.ids,
		"river_centres": context.river_centres,
		"path_centres": context.path_centres,
		"path_half_widths": context.path_half_widths,
	}
	var chunks: Dictionary = ClassDB.class_call_static(
		VoxelMesher.NATIVE_CLASS, &"build_overworld_columns", context.area, settings, tables, noises
	)
	return chunks


## River and path centres per depth of the area, looked up once instead of per column.
static func _make_context(
	grid: VoxelGrid,
	palette: VoxelPalette,
	params: OverworldParams,
	layout: OverworldLayout,
	area: Rect2i
) -> OverworldContext:
	var context := make_column_context(grid, palette, params, layout)
	context.area = area
	context.first_z = area.position.y
	for z in range(area.position.y, area.end.y):
		context.river_centres.append(layout.river_center(z))
		context.path_centres.append(layout.path_center(z))
		context.path_half_widths.append(layout.path_half_width(z))
	return context


static func make_column_context(
	grid: VoxelGrid, palette: VoxelPalette, params: OverworldParams, layout: OverworldLayout
) -> OverworldContext:
	var context := OverworldContext.new()
	context.terrain = TerrainBuilder.make_context(grid, palette, params)
	context.layout = layout
	context.path_start = layout.door().z
	context.wobble.seed = params.world_seed + 41
	context.wobble.frequency = 0.25
	return context


static func _build_column(context: OverworldContext, x: int, z: int) -> void:
	var terrain := context.terrain
	var index := z - context.first_z
	var row := Vector3(
		context.river_centres[index], context.path_centres[index], context.path_half_widths[index]
	)
	var column := sample_base_column(context, x, z, row)
	if column.x == terrain.params.ground_y - 1:
		TerrainBuilder.write_meadow_column(terrain, x, z, column.y)
		return
	var position := Vector3i(x, column.x, z)
	terrain.grid.set_voxel(position, column.y)
	if column.y != terrain.ids[&"water"] and column.y != terrain.ids[&"water_deep"]:
		terrain.grid.set_voxel(position + Vector3i.DOWN, terrain.ids[&"trail_earth_dark"])


## Voxel y and material ID before puddles and boulders. The row carries the same float32
## river centre, path centre and path half-width as the fine builder's native input.
static func sample_base_column(context: OverworldContext, x: int, z: int, row: Vector3) -> Vector2i:
	var terrain := context.terrain
	var top := terrain.params.ground_y - 1
	var river_width := context.layout.params.river_width
	var offset := absf(x - row.x)
	if offset <= river_width / 2.0:
		var deep_share := smoothstep(river_width * 0.35, river_width * 0.12, offset)
		var deep := TerrainBuilder.roll(terrain, x, z, SALT_DEEP) < deep_share
		return Vector2i(top - 1, terrain.ids[&"water_deep" if deep else &"water"])
	if z >= context.path_start:
		var margin := context.layout.path_margin(x, z, row.y, row.z)
		if margin >= 0.0:
			return Vector2i(top - TRAIL_DEPTH, _trail_id(context, x, z, margin))
	var strength := context.layout.forest_strength(x, z)
	var edge_mix := inverse_lerp(TerrainBuilder.EDGE_BAND.x, TerrainBuilder.EDGE_BAND.y, strength)
	if TerrainBuilder.roll(terrain, x, z, SALT_EDGE) < edge_mix:
		return Vector2i(top, _shaded_id(terrain, x, z))
	return Vector2i(top, TerrainBuilder.meadow_id(terrain, x, z))


static func _trail_id(context: OverworldContext, x: int, z: int, margin: float) -> int:
	var terrain := context.terrain
	var patch := terrain.speckle.get_noise_2d(x, z) + context.wobble.get_noise_2d(x, z) * 0.25
	if TerrainBuilder.roll(terrain, x, z, SALT_PEBBLE) < 0.035:
		return terrain.ids[&"trail_pebble"]
	if margin < 1.4 or patch < -0.14:
		return terrain.ids[&"trail_earth_dark"]
	if patch > 0.12:
		return terrain.ids[&"trail_earth_light"]
	return terrain.ids[&"trail_earth"]


static func _shaded_id(terrain: TerrainBuilder.TerrainContext, x: int, z: int) -> int:
	var value := (
		terrain.patches.get_noise_2d(x * 4, z * 4) + terrain.speckle.get_noise_2d(x, z) * 0.3
	)
	if value > 0.15:
		return terrain.ids[&"undergrowth_light"] if value > 0.45 else terrain.ids[&"undergrowth"]
	return terrain.ids[&"meadow_dark"]


static func get_puddle_radii(index: int) -> Vector2:
	var width := lerpf(PUDDLE_WIDTH.x, PUDDLE_WIDTH.y, float((index * 5 + 2) % 7) / 6.0)
	var length := lerpf(PUDDLE_LENGTH.x, PUDDLE_LENGTH.y, float((index * 3 + 4) % 8) / 7.0)
	return Vector2(width, length)


static func get_puddle_distance(
	context: OverworldContext, point: Vector2i, centre: Vector2i, radii: Vector2
) -> float:
	var distance := (Vector2(point - centre) / radii).length()
	return distance - context.wobble.get_noise_2d(point.x, point.y) * PUDDLE_WOBBLE


## Lower the water by one voxel and leave an uneven rim of wet earth around it.
static func _sink_puddle(context: OverworldContext, centre: Vector2i, index: int) -> void:
	var radii := get_puddle_radii(index)
	var bounds := get_puddle_bounds(centre, radii).intersection(context.area)
	for z in range(bounds.position.y, bounds.end.y):
		for x in range(bounds.position.x, bounds.end.x):
			var distance := get_puddle_distance(context, Vector2i(x, z), centre, radii)
			if distance > 1.0 + PUDDLE_MUD_RIM:
				continue
			if context.layout.is_on_path(x, z) and not context.layout.is_river(x, z):
				_paint_puddle_column(context.terrain, x, z, distance <= 1.0)


static func get_puddle_bounds(centre: Vector2i, radii: Vector2) -> Rect2i:
	var reach := Vector2i((radii * (1.0 + PUDDLE_WOBBLE + PUDDLE_MUD_RIM)).ceil())
	return Rect2i(centre - reach, reach * 2 + Vector2i.ONE)


static func _paint_puddle_column(
	terrain: TerrainBuilder.TerrainContext, x: int, z: int, wet: bool
) -> void:
	var top := Vector3i(x, terrain.params.ground_y - 1 - TRAIL_DEPTH, z)
	if wet:
		terrain.grid.set_voxel(top, 0)
		terrain.grid.set_voxel(top + Vector3i.DOWN, terrain.ids[&"water"])
	elif terrain.grid.get_voxel(top) != 0:
		terrain.grid.set_voxel(top, terrain.ids[&"trail_mud"])


static func get_stone_radius(centre: Vector2i) -> int:
	return STONE_RADIUS.x + (centre.x + centre.y) % (STONE_RADIUS.y - STONE_RADIUS.x + 1)


static func get_stone_bounds(centre: Vector2i, radius: int) -> Rect2i:
	return Rect2i(centre - Vector2i.ONE * radius, Vector2i.ONE * (radius * 2 + 1))


## A domed boulder rising from the river bed, its highest voxels STONE_DOME above the meadow.
static func sample_stone_column(
	terrain: TerrainBuilder.TerrainContext, offset: Vector2i, point: Vector2i, radius: int
) -> Vector2i:
	var distance := Vector2(offset).length()
	if distance > radius + 0.3:
		return Vector2i.ZERO
	var height := roundi((1.0 - distance / (radius + 1.0)) * STONE_DOME)
	var pick := WorldHash.range_int(
		terrain.params.world_seed, point.x, point.y, SALT_STONE, 0, STONES.size() - 1
	)
	return Vector2i(terrain.params.ground_y - 1 + height, terrain.ids[STONES[pick]])


static func _add_stone(context: OverworldContext, centre: Vector2i) -> void:
	var terrain := context.terrain
	var bottom := terrain.params.ground_y - 2
	var radius := get_stone_radius(centre)
	var bounds := get_stone_bounds(centre, radius).intersection(context.area)
	for z in range(bounds.position.y, bounds.end.y):
		for x in range(bounds.position.x, bounds.end.x):
			var point := Vector2i(x, z)
			var column := sample_stone_column(terrain, point - centre, point, radius)
			if column.y != 0:
				terrain.grid.fill_box(Vector3i(x, bottom, z), Vector3i(x, column.x, z), column.y)
