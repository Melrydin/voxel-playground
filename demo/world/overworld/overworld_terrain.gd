@tool
class_name OverworldTerrain
## The overworld ground in ref3's colours: a meadow with green shade under the edge forest,
## a sunken river with exposed stones, and a footpath with recessed puddles. The ground is two
## voxels thick and has no side walls; the edge forest hides the end.

const STONES: Array[StringName] = [&"river_stone", &"river_stone_dark"]
const TRAIL_DEPTH := 1
const PUDDLE_WIDTH := Vector2(4.5, 9.0)
const PUDDLE_LENGTH := Vector2(8.0, 18.0)
const PUDDLE_WOBBLE := 0.32
const PUDDLE_MUD_RIM := 0.26
const STONE_RADIUS := Vector2i(3, 6)
const STONE_DOME := 3
const SALT_STONE := 14
const BUILD_COLUMNS := &"build_overworld_columns"

const COLUMN_CLASS := &"OverworldColumnsNative"
const DESCRIPTOR := "res://demo/native/bin/overworld.gdextension.cfg"

static var _has_native_columns := _load_columns()


class OverworldContext:
	var terrain: TerrainBuilder.TerrainContext
	var layout: OverworldLayout
	var river_centres := PackedFloat32Array()
	var path_centres := PackedFloat32Array()
	var path_half_widths := PackedFloat32Array()
	var path_start: int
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
	var chunks := _build_native_columns(context)
	if chunks.is_empty():
		return
	for key: Vector3i in chunks:
		_write_column_chunk(grid, key, chunks[key])
	var puddles := layout.puddle_centres()
	for index in puddles.size():
		_sink_puddle(context, puddles[index], index)
	for stone in layout.river_stones():
		_add_stone(context, stone)


static func _write_column_chunk(grid: VoxelGrid, key: Vector3i, generated: PackedByteArray) -> void:
	var existing := grid.get_chunk(key)
	if existing.is_empty():
		grid.set_chunk(key, generated)
		return
	# Base columns emit only solid writes. Puddles clear voxels separately after this merge.
	for index in generated.size():
		if generated[index] != 0:
			existing[index] = generated[index]
	grid.set_chunk(key, existing)


static func _build_native_columns(context: OverworldContext) -> Dictionary:
	if not _has_native_columns:
		VoxelLog.error("Missing native Overworld columns", "Overworld")
		return {}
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
	return ClassDB.class_call_static(
		COLUMN_CLASS, BUILD_COLUMNS, context.area, settings, tables, noises
	)


## River and path centres per depth of the area, looked up once instead of per column.
static func _make_context(
	grid: VoxelGrid,
	palette: VoxelPalette,
	params: OverworldParams,
	layout: OverworldLayout,
	area: Rect2i
) -> OverworldContext:
	var context := OverworldContext.new()
	context.terrain = TerrainBuilder.make_context(grid, palette, params)
	context.layout = layout
	context.path_start = layout.door().z
	context.wobble.seed = params.world_seed + 41
	context.wobble.frequency = 0.25
	context.area = area
	for z in range(area.position.y, area.end.y):
		context.river_centres.append(layout.river_center(z))
		context.path_centres.append(layout.path_center(z))
		context.path_half_widths.append(layout.path_half_width(z))
	return context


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


static func _load_columns() -> bool:
	if not ClassDB.class_exists(COLUMN_CLASS):
		GDExtensionManager.load_extension(DESCRIPTOR)
	return ClassDB.class_has_method(COLUMN_CLASS, BUILD_COLUMNS)
