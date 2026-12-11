@tool
class_name OverworldTerrain
## The overworld ground in ref3's colours: TerrainBuilder's meadow, green shade under the edge
## forest (ref3 has no bare earth), a river
## sunk one voxel below the meadow with stones poking out, and the footpath with puddles sunk
## into it. The ground is two voxels thick and has no side walls; the edge forest hides the end.

const STONES: Array[StringName] = [&"river_stone", &"river_stone_dark"]
const PUDDLE_RADIUS := Vector2i(4, 9)
const PUDDLE_WOBBLE := 0.3
const STONE_RADIUS := Vector2i(3, 6)
const STONE_DOME := 3


class OverworldContext:
	var terrain: TerrainBuilder.TerrainContext
	var layout: OverworldLayout
	var river_centres := PackedFloat32Array()
	var path_centres := PackedFloat32Array()
	var wobble := FastNoiseLite.new()


static func build(
	grid: VoxelGrid, palette: VoxelPalette, params: OverworldParams, layout: OverworldLayout
) -> void:
	var context := _make_context(grid, palette, params, layout)
	for z in params.map_size:
		for x in params.map_size:
			_build_column(context, x, z)
	for puddle_index in layout.puddle_centres().size():
		_sink_puddle(context, puddle_index)
	for stone in layout.river_stones():
		_add_stone(context, stone)


## River and path centres per depth, looked up once instead of per column.
static func _make_context(
	grid: VoxelGrid, palette: VoxelPalette, params: OverworldParams, layout: OverworldLayout
) -> OverworldContext:
	var context := OverworldContext.new()
	context.terrain = TerrainBuilder.make_context(grid, palette, params)
	context.layout = layout
	context.wobble.seed = params.world_seed + 41
	context.wobble.frequency = 0.25
	for z in params.map_size:
		context.river_centres.append(layout.river_center(z))
		context.path_centres.append(layout.path_center(z))
	return context


static func _build_column(context: OverworldContext, x: int, z: int) -> void:
	var terrain := context.terrain
	var top := terrain.params.ground_y - 1
	var params := context.layout.params
	var offset := absf(x - context.river_centres[z])
	if offset <= params.river_width / 2.0:
		var deep_share := smoothstep(params.river_width * 0.35, params.river_width * 0.12, offset)
		var deep := terrain.rng.randf() < deep_share
		terrain.grid.set_voxel(
			Vector3i(x, top - 1, z), terrain.ids[&"water_deep" if deep else &"water"]
		)
		return
	if context.layout.is_on_path(x, z):
		var stone := terrain.rng.randf() < 0.15
		terrain.grid.set_voxel(
			Vector3i(x, top, z), terrain.ids[&"path_stone" if stone else &"path"]
		)
		terrain.grid.set_voxel(Vector3i(x, top - 1, z), terrain.ids[&"path"])
		return
	var strength := context.layout.forest_strength(x, z)
	var edge_mix := inverse_lerp(TerrainBuilder.EDGE_BAND.x, TerrainBuilder.EDGE_BAND.y, strength)
	TerrainBuilder.build_meadow_column(terrain, x, z)
	if terrain.rng.randf() < edge_mix:
		_shade_column(terrain, x, z)


## Under the edge forest the meadow turns into dark grass and undergrowth.
static func _shade_column(terrain: TerrainBuilder.TerrainContext, x: int, z: int) -> void:
	var value := (
		terrain.patches.get_noise_2d(x * 4, z * 4) + terrain.speckle.get_noise_2d(x, z) * 0.3
	)
	var id := terrain.ids[&"meadow_dark"]
	if value > 0.15:
		id = terrain.ids[&"undergrowth_light"] if value > 0.45 else terrain.ids[&"undergrowth"]
	terrain.grid.set_voxel(Vector3i(x, terrain.params.ground_y - 1, z), id)


## A puddle is the path's top voxel taken away and water one below, so it sits a little lower
## than the path around it, like the puddles in ref2.
static func _sink_puddle(context: OverworldContext, index: int) -> void:
	var centre: Vector2i = context.layout.puddle_centres()[index]
	var radius := PUDDLE_RADIUS.x + (index * 7919) % (PUDDLE_RADIUS.y - PUDDLE_RADIUS.x + 1)
	var terrain := context.terrain
	var top := terrain.params.ground_y - 1
	for z in range(centre.y - radius - 3, centre.y + radius + 4):
		for x in range(centre.x - radius - 3, centre.x + radius + 4):
			var reach := radius * (1.0 + context.wobble.get_noise_2d(x, z) * PUDDLE_WOBBLE)
			if Vector2(x - centre.x, z - centre.y).length() > reach:
				continue
			if not context.layout.is_on_path(x, z) and Vector2i(x, z) != centre:
				continue
			terrain.grid.set_voxel(Vector3i(x, top, z), 0)
			terrain.grid.set_voxel(Vector3i(x, top - 1, z), terrain.ids[&"water"])


## A domed boulder rising from the river bed, its highest voxels STONE_DOME above the meadow.
static func _add_stone(context: OverworldContext, centre: Vector2i) -> void:
	var terrain := context.terrain
	var top := terrain.params.ground_y - 1
	var radius := STONE_RADIUS.x + (centre.x + centre.y) % (STONE_RADIUS.y - STONE_RADIUS.x + 1)
	for z in range(centre.y - radius, centre.y + radius + 1):
		for x in range(centre.x - radius, centre.x + radius + 1):
			var distance := Vector2(x - centre.x, z - centre.y).length()
			if distance > radius + 0.3:
				continue
			var height := roundi((1.0 - distance / (radius + 1.0)) * STONE_DOME)
			var material := terrain.ids[STONES[terrain.rng.randi_range(0, STONES.size() - 1)]]
			terrain.grid.fill_box(Vector3i(x, top - 1, z), Vector3i(x, top + height, z), material)
