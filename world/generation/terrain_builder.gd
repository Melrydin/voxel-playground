@tool
class_name TerrainBuilder
## The island in the colours of ref1_insel.png: a hollow square with dirt side walls, a
## yellow-green meadow with tufts and flowers in front, dark forest floor with undergrowth
## and ferns where WorldLayout says forest, a dark needle spot under every pine, and a
## frayed footpath from the cabin to the front edge.

const PATH_FRAY := 3
const TUFT_MAX_HEIGHT := 4
const FERN_HEIGHT := Vector2i(2, 6)
const FERN_DENSITY := 0.06
const NEEDLE_SPOT_RADIUS := 12
## Between these forest strengths meadow and forest floor mix, so the edge is not a line.
const EDGE_BAND := Vector2(0.3, 0.5)
## WorldHash salts, one per random decision, so the decisions never correlate.
const SALT_PATH_STONE := 1
const SALT_EDGE := 2
const SALT_FERN := 3
const SALT_FERN_HEIGHT := 4
const SALT_PLANT := 5
const SALT_FLOWER := 6
const SALT_TUFT := 7
const FLOWERS: Array[StringName] = [
	&"flower_white", &"flower_yellow", &"flower_red", &"flower_purple"
]


class TerrainContext:
	var grid: VoxelGrid
	var params: WorldParams
	var layout: WorldLayout
	var path_rect: Rect2i
	var patches := FastNoiseLite.new()
	var speckle := FastNoiseLite.new()
	var fray := FastNoiseLite.new()
	var ids: Dictionary[StringName, int] = {}


static func build(
	grid: VoxelGrid,
	palette: VoxelPalette,
	params: DioramaParams,
	layout: WorldLayout,
	placements: Array[AssetPlacement],
	path_rect: Rect2i
) -> void:
	var context := make_context(grid, palette, params, path_rect)
	context.layout = layout
	for z in params.island_size:
		for x in params.island_size:
			_build_column(context, x, z)
	_build_side_walls(context)
	for placement in placements:
		if String(placement.asset).begins_with("pine"):
			_add_needle_spot(context, placement.position)


static func make_context(
	grid: VoxelGrid, palette: VoxelPalette, params: WorldParams, path_rect := Rect2i()
) -> TerrainContext:
	var context := TerrainContext.new()
	context.grid = grid
	context.params = params
	context.path_rect = path_rect
	_configure_noise(context.patches, params.world_seed, 0.004)
	_configure_noise(context.speckle, params.world_seed + 1, 0.06)
	_configure_noise(context.fray, params.world_seed + 2, 0.05)
	for material in palette.materials:
		context.ids[material.name] = palette.id_of(material.name)
	return context


## The column's random number in [0, 1) for one decision.
static func roll(context: TerrainContext, x: int, z: int, salt: int) -> float:
	return WorldHash.unit(context.params.world_seed, x, z, salt)


static func _configure_noise(noise: FastNoiseLite, noise_seed: int, frequency: float) -> void:
	noise.seed = noise_seed
	noise.frequency = frequency
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH


static func _build_column(context: TerrainContext, x: int, z: int) -> void:
	var top := context.params.ground_y - 1
	if _is_on_path(context, x, z):
		var stone := roll(context, x, z, SALT_PATH_STONE) < 0.15
		var path_id := context.ids[&"path_stone"] if stone else context.ids[&"path"]
		context.grid.set_voxel(Vector3i(x, top, z), path_id)
		context.grid.set_voxel(Vector3i(x, top - 1, z), context.ids[&"path"])
		return
	var strength := context.layout.forest_strength(x, z)
	var edge_mix := inverse_lerp(EDGE_BAND.x, EDGE_BAND.y, strength)
	if roll(context, x, z, SALT_EDGE) < edge_mix:
		build_forest_column(context, x, z)
	else:
		build_meadow_column(context, x, z)


static func build_meadow_column(context: TerrainContext, x: int, z: int) -> void:
	write_meadow_column(context, x, z, meadow_id(context, x, z))


static func write_meadow_column(context: TerrainContext, x: int, z: int, material: int) -> void:
	var top := context.params.ground_y - 1
	context.grid.set_voxel(Vector3i(x, top, z), material)
	context.grid.set_voxel(Vector3i(x, top - 1, z), context.ids[&"meadow_dark"])
	_maybe_add_plant(context, Vector3i(x, top + 1, z))


## Patches of bright undergrowth on dark earth; ferns grow out of the undergrowth.
static func build_forest_column(context: TerrainContext, x: int, z: int) -> void:
	var top := context.params.ground_y - 1
	var value := (
		context.patches.get_noise_2d(x * 4, z * 4) + context.speckle.get_noise_2d(x, z) * 0.3
	)
	var id := context.ids[&"forest_floor"]
	if value > 0.15:
		id = context.ids[&"undergrowth_light"] if value > 0.45 else context.ids[&"undergrowth"]
	elif context.speckle.get_noise_2d(x * 3, z * 3) > 0.3:
		id = context.ids[&"forest_floor_dark"]
	context.grid.set_voxel(Vector3i(x, top, z), id)
	context.grid.set_voxel(Vector3i(x, top - 1, z), context.ids[&"forest_floor_dark"])
	if value > 0.15 and roll(context, x, z, SALT_FERN) < FERN_DENSITY:
		var height := WorldHash.range_int(
			context.params.world_seed, x, z, SALT_FERN_HEIGHT, FERN_HEIGHT.x, FERN_HEIGHT.y
		)
		var base := Vector3i(x, top + 1, z)
		context.grid.fill_box(base, base + Vector3i(0, height - 1, 0), context.ids[&"undergrowth"])


static func _is_on_path(context: TerrainContext, x: int, z: int) -> bool:
	var rect := context.path_rect
	if z < rect.position.y or z >= rect.end.y:
		return false
	var left := rect.position.x + roundi(context.fray.get_noise_1d(z) * PATH_FRAY)
	var right := rect.end.x + roundi(context.fray.get_noise_1d(z + 5000) * PATH_FRAY)
	return x >= left and x < right


static func meadow_id(context: TerrainContext, x: int, z: int) -> int:
	var value := context.patches.get_noise_2d(x, z) + context.speckle.get_noise_2d(x, z) * 0.15
	if value < -0.15:
		return context.ids[&"meadow_dark"]
	if value > 0.2:
		return context.ids[&"meadow_light"]
	return context.ids[&"meadow_mid"]


static func _maybe_add_plant(context: TerrainContext, base: Vector3i) -> void:
	var chance := roll(context, base.x, base.z, SALT_PLANT)
	var params := context.params
	if chance < params.flower_density:
		context.grid.fill_box(base, base + Vector3i(0, 1, 0), context.ids[&"grass_tuft"])
		var pick := WorldHash.range_int(
			params.world_seed, base.x, base.z, SALT_FLOWER, 0, FLOWERS.size() - 1
		)
		var flower: StringName = FLOWERS[pick]
		context.grid.set_voxel(base + Vector3i(0, 2, 0), context.ids[flower])
	elif chance < params.flower_density + params.grass_tuft_density:
		var height := WorldHash.range_int(
			params.world_seed, base.x, base.z, SALT_TUFT, 1, TUFT_MAX_HEIGHT
		)
		context.grid.fill_box(base, base + Vector3i(0, height - 1, 0), context.ids[&"grass_tuft"])


## Fallen needles under a pine: dark ground, nothing growing out of it.
static func _add_needle_spot(context: TerrainContext, foot: Vector3i) -> void:
	var top := context.params.ground_y - 1
	var radius := NEEDLE_SPOT_RADIUS
	var size := context.params.world_size()
	for z in range(maxi(foot.z - radius, 0), mini(foot.z + radius + 1, size)):
		for x in range(maxi(foot.x - radius, 0), mini(foot.x + radius + 1, size)):
			if Vector2(x - foot.x, z - foot.z).length() > radius:
				continue
			context.grid.set_voxel(Vector3i(x, top, z), context.ids[&"forest_floor_dark"])
			context.grid.fill_box(
				Vector3i(x, top + 1, z), Vector3i(x, top + 1 + FERN_HEIGHT.y, z), 0
			)


static func _build_side_walls(context: TerrainContext) -> void:
	var size := context.params.world_size()
	var thickness := (context.params as DioramaParams).edge_thickness
	for depth in thickness:
		for along in size:
			_build_wall_column(context, along, depth)
			_build_wall_column(context, along, size - 1 - depth)
			_build_wall_column(context, depth, along)
			_build_wall_column(context, size - 1 - depth, along)


static func _build_wall_column(context: TerrainContext, x: int, z: int) -> void:
	var wall_top := context.params.ground_y - 3
	var overhang := 2 + roundi((context.speckle.get_noise_2d(x * 3, z * 3) + 1.0) * 1.5)
	var forest := context.layout.forest_strength(x, z) >= EDGE_BAND.y
	var top_id := context.ids[&"forest_floor_dark"] if forest else context.ids[&"meadow_dark"]
	for y in range(0, wall_top + 1):
		var id := context.ids[&"dirt"]
		if y > wall_top - overhang:
			id = top_id
		elif context.speckle.get_noise_3d(x, y * 2, z) > 0.1:
			id = context.ids[&"dirt_dark"]
		context.grid.set_voxel(Vector3i(x, y, z), id)
