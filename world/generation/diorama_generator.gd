@tool
class_name DioramaGenerator
extends Node3D
## Builds a whole world from its WorldParams: the terrain as region meshes from the voxel grid,
## and the voxel assets (cabin, trees, bushes) placed as instances. Generated children have no owner, so
## they are never saved into the scene.

signal generated(stats: Dictionary)

const SHADER := preload("res://voxel/shaders/voxel.gdshader")
const WATER_SHADER := preload("res://voxel/shaders/water.gdshader")
const WINDOW_EMISSION := 3.0
## From the cabin pivot to the ground in front of its door (CabinRecipe.DOOR_CENTER, front
## wall plus step); the footpath starts there.
const CABIN_DOOR_OFFSET := Vector3i(-12, 0, 35)
## Folders whose scripts shape the meshes; their source is part of the cache key.
## Recipes are not listed: they reach the world only through the asset files, which are in
## the key on their own.
const CODE_FOLDERS: Array[String] = ["res://voxel", "res://world"]
const CODE_EXCLUDED: Array[String] = ["mesh_cache.gd"]
## Agents walk on the terrain but never shape it.
const CODE_EXCLUDED_FOLDERS: Array[String] = ["res://world/agents/"]
## Each terrain region mesh carries its voxel count, so a cached start still knows it.
const VOXEL_COUNT_META := &"voxel_count"
const SHADOWS_ONLY := GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
const NO_SHADOW := GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
const SHADOW_ON := GeometryInstance3D.SHADOW_CASTING_SETTING_ON
## One voxel thin details (window frames) vanish from a half-resolution shadow copy; placed
## once, these assets cast their own shadow for little cost.
const OWN_SHADOW_ASSETS: Array[StringName] = [&"cabin"]
## Assets that keep still in the wind.
const STILL_ASSETS: Array[StringName] = [&"cabin", &"factory_hall", &"workshop", &"sheep_pen"]
## Leafless twins swapped in for winter by set_leafless.
const SEASONAL_VARIANTS := SeasonalAssets.VARIANTS
## Metres of hysteresis at lod_distance, so a tile on the line does not flip every frame.
const LOD_RANGE_MARGIN := 1.0

@export var params: WorldParams
@export var use_cache: bool = true
@export var asset_folder: String = AssetLibrary.ASSET_FOLDER
@export var asset_cache_root: String = AssetLibrary.CACHE_ROOT
@export_tool_button("Neu generieren") var regenerate_action: Callable = regenerate

## The stats of the last generate(); the main scene reads them after the signal has fired.
var last_stats: Dictionary = {}
## The plan of the last generate(), for nodes that place more on the same world.
var last_plan: WorldPlan
var _opaque_material: ShaderMaterial
var _emissive_material: ShaderMaterial
var _lod_opaque_material: ShaderMaterial
var _lod_emissive_material: ShaderMaterial
var _sway_opaque_material: ShaderMaterial
var _sway_emissive_material: ShaderMaterial
var _water_material: ShaderMaterial
var _seasonal := SeasonalAssets.new()


## The three node layers of asset instances: full meshes near the camera, the copies that cast
## their shadow there, and the copies that replace both further away.
class AssetLayers:
	var near: Node3D
	var shadows: Node3D
	var far: Node3D


## Everything the terrain and the asset instances are derived from.
class WorldPlan:
	var palette: VoxelPalette
	var blueprint: WorldBlueprint
	var assets: Dictionary[StringName, VoxelAsset]
	var placements: Array[AssetPlacement]
	var asset_key: String


func _ready() -> void:
	generate()


func regenerate() -> void:
	generate(true)


func generate(force: bool = false) -> void:
	if params == null:
		params = DioramaParams.new()
	_ensure_materials()
	var start := Time.get_ticks_msec()
	var stats := {"voxels": 0, "from_cache": false}
	var plan := plan_world(params, asset_folder)
	apply_palette(plan.palette)
	last_plan = plan
	var meshes := _load_or_build(force, stats, plan)
	_water_material = make_water_material(plan.blueprint.flow_map(), params)
	_spawn_chunks(meshes)
	stats.asset_triangles = _spawn_assets(plan)
	GenerationStats.count_into(stats, meshes, plan)
	stats.seconds = (Time.get_ticks_msec() - start) / 1000.0
	Log.info("diorama ready: %s" % stats, "Generator")
	last_stats = stats
	generated.emit(stats)


static func code_sources() -> PackedStringArray:
	var paths := PackedStringArray()
	for folder in CODE_FOLDERS:
		for path in MeshCache.collect_scripts(folder):
			if not CODE_EXCLUDED.has(path.get_file()) and not _in_excluded_folder(path):
				paths.append(path)
	return paths


static func _in_excluded_folder(path: String) -> bool:
	return CODE_EXCLUDED_FOLDERS.any(func(folder: String) -> bool: return path.begins_with(folder))


## The asset key belongs in it too: asset sizes move the placements, and those shape the
## terrain (needle spots, the footpath).
static func cache_key_for(world: WorldParams, asset_key: String) -> String:
	var sources := asset_key
	for path in code_sources():
		sources += (load(path) as GDScript).source_code
	return "%s_%x" % [world.cache_key(), hash(sources)]


static func plan_world(world: WorldParams, folder: String) -> WorldPlan:
	var plan := WorldPlan.new()
	plan.palette = DefaultPalette.build()
	plan.blueprint = world.create_blueprint()
	plan.assets = AssetLibrary.load_folder(folder, plan.palette)
	var footprints: Dictionary[StringName, int] = {}
	var bounds: Dictionary[StringName, Rect2i] = {}
	for asset_name in plan.assets:
		var asset := plan.assets[asset_name]
		footprints[asset_name] = AssetPlacer.footprint_of(asset)
		bounds[asset_name] = AssetPlacer.footprint_rect_of(asset)
	plan.placements = plan.blueprint.place_assets(footprints, bounds)
	plan.asset_key = AssetLibrary.cache_key(folder, world.voxel_size, plan.assets)
	return plan


func _load_or_build(
	force: bool, stats: Dictionary, plan: WorldPlan
) -> Dictionary[Vector3i, ArrayMesh]:
	var cache := MeshCache.new(
		cache_key_for(params, plan.asset_key), MeshCache.root + params.cache_suffix()
	)
	if use_cache and not force and cache.has_all():
		var cached := cache.load_all()
		if not cached.is_empty():
			stats.from_cache = true
			return _by_chunk_key(cached)
	var meshes := _build_meshes(stats, plan)
	if use_cache:
		cache.save_all(_by_chunk_name(meshes))
	return meshes


static func _by_chunk_key(named: Dictionary[String, ArrayMesh]) -> Dictionary[Vector3i, ArrayMesh]:
	var meshes: Dictionary[Vector3i, ArrayMesh] = {}
	for chunk_name in named:
		meshes[MeshCache.key_from_name(chunk_name)] = named[chunk_name]
	return meshes


static func _by_chunk_name(
	meshes: Dictionary[Vector3i, ArrayMesh]
) -> Dictionary[String, ArrayMesh]:
	var named: Dictionary[String, ArrayMesh] = {}
	for key in meshes:
		named[MeshCache.chunk_name(key)] = meshes[key]
	return named


## Rebuilt on every generate: the shader needs the current voxel size to find each cube.
func _ensure_materials() -> void:
	_opaque_material = make_material(0.0, params.voxel_size)
	_emissive_material = make_material(WINDOW_EMISSION, params.voxel_size)
	_sway_opaque_material = make_material(0.0, params.voxel_size, params.wind_sway)
	_sway_emissive_material = make_material(WINDOW_EMISSION, params.voxel_size, params.wind_sway)
	_lod_opaque_material = make_material(0.0, params.voxel_size * 2.0, params.wind_sway)
	_lod_emissive_material = make_material(
		WINDOW_EMISSION, params.voxel_size * 2.0, params.wind_sway
	)


static func make_material(
	emission_energy: float, voxel_size: float, wind_sway: float = 0.0
) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = SHADER
	material.set_shader_parameter(&"voxel_size", voxel_size)
	material.set_shader_parameter(&"wind_sway", wind_sway)
	if emission_energy > 0.0:
		material.set_shader_parameter(&"emission_energy", emission_energy)
	return material


## The shaders read every material colour from this global texture, the asset preview too.
static func apply_palette(palette: VoxelPalette) -> void:
	var texture := ImageTexture.create_from_image(SeasonPalette.build_image(palette))
	RenderingServer.global_shader_parameter_set(&"voxel_palette", texture)


## A world without water still gets a material, so a stray water voxel shows instead of failing.
static func make_water_material(flow: Image, world: WorldParams) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = WATER_SHADER
	material.set_shader_parameter(&"voxel_size", world.voxel_size)
	material.set_shader_parameter(&"map_size_m", world.world_size() * world.voxel_size)
	if flow != null:
		material.set_shader_parameter(&"flow_map", ImageTexture.create_from_image(flow))
	return material


func _build_meshes(stats: Dictionary, plan: WorldPlan) -> Dictionary[Vector3i, ArrayMesh]:
	var build_start := Time.get_ticks_msec()
	var grid := build_grid(params, plan)
	stats.build_seconds = (Time.get_ticks_msec() - build_start) / 1000.0
	var mesh_start := Time.get_ticks_msec()
	var meshes := _mesh_grid(grid, plan.palette)
	stats.mesh_seconds = (Time.get_ticks_msec() - mesh_start) / 1000.0
	return meshes


static func build_grid(_world: WorldParams, plan: WorldPlan) -> VoxelGrid:
	var grid := VoxelGrid.new()
	plan.blueprint.build_terrain(grid, plan.palette, plan.placements)
	return grid


## Chunks stay the unit of meshing; each worker meshes one region's chunks and joins them.
func _mesh_grid(grid: VoxelGrid, palette: VoxelPalette) -> Dictionary[Vector3i, ArrayMesh]:
	var regions := group_by_region(grid.chunk_keys(), params.terrain_region_chunks)
	var keys: Array[Vector3i] = regions.keys()
	var results: Array[Dictionary] = []
	results.resize(keys.size())
	var voxel_size := params.voxel_size
	var region_chunks := params.terrain_region_chunks
	var mesh_one := func(index: int) -> void:
		var chunks: Array[Vector3i] = regions[keys[index]]
		results[index] = mesh_region(grid, palette, keys[index], chunks, region_chunks, voxel_size)
	var task := WorkerThreadPool.add_group_task(mesh_one, keys.size())
	WorkerThreadPool.wait_for_group_task_completion(task)
	var meshes: Dictionary[Vector3i, ArrayMesh] = {}
	for index in keys.size():
		var mesh := VoxelMesher.build_mesh(results[index], null, null)
		if mesh != null:
			mesh.set_meta(VOXEL_COUNT_META, _region_voxel_count(grid, regions[keys[index]]))
			meshes[keys[index]] = mesh
	return meshes


## The region holding a chunk: a square of region_chunks × region_chunks chunks over the full
## height, so its key has y = 0. Floors negative keys.
static func region_of(chunk_key: Vector3i, region_chunks: int) -> Vector3i:
	return Vector3i(
		floori(float(chunk_key.x) / region_chunks), 0, floori(float(chunk_key.z) / region_chunks)
	)


static func group_by_region(
	chunk_keys: Array[Vector3i], region_chunks: int
) -> Dictionary[Vector3i, Array]:
	var regions: Dictionary[Vector3i, Array] = {}
	for key in chunk_keys:
		var region := region_of(key, region_chunks)
		if not regions.has(region):
			regions[region] = [] as Array[Vector3i]
		regions[region].append(key)
	return regions


## Safe on worker threads: only reads the grid.
static func mesh_region(
	grid: VoxelGrid,
	palette: VoxelPalette,
	region: Vector3i,
	chunk_keys: Array[Vector3i],
	region_chunks: int,
	voxel_size: float
) -> Dictionary:
	var origin := region * region_chunks * VoxelGrid.CHUNK_SIZE
	var parts: Array[Dictionary] = []
	var offsets := PackedVector3Array()
	for key in chunk_keys:
		parts.append(VoxelMesher.build_chunk_arrays(grid, palette, key, voxel_size))
		offsets.append(Vector3(key * VoxelGrid.CHUNK_SIZE - origin) * voxel_size)
	return VoxelMesher.merge_arrays(parts, offsets)


static func _region_voxel_count(grid: VoxelGrid, chunk_keys: Array) -> int:
	var total := 0
	for key: Vector3i in chunk_keys:
		total += grid.chunk_voxel_count(key)
	return total


func _container(container_name: String) -> Node3D:
	var container := get_node_or_null(container_name) as Node3D
	if container == null:
		container = Node3D.new()
		container.name = container_name
		add_child(container)
	for child in container.get_children():
		container.remove_child(child)
		child.free()
	return container


func _spawn_chunks(meshes: Dictionary[Vector3i, ArrayMesh]) -> void:
	var container := _container("Chunks")
	var region_length := params.terrain_region_chunks * VoxelGrid.CHUNK_SIZE * params.voxel_size
	for key in meshes:
		var instance := MeshInstance3D.new()
		instance.name = MeshCache.chunk_name(key)
		instance.mesh = meshes[key]
		instance.position = Vector3(key) * region_length
		for surface in instance.mesh.get_surface_count():
			instance.set_surface_override_material(
				surface, _surface_material(instance.mesh.surface_get_name(surface))
			)
		container.add_child(instance)


func _surface_material(surface_name: String) -> ShaderMaterial:
	match surface_name:
		"emissive":
			return _emissive_material
		"water":
			return _water_material
	return _opaque_material


## One MultiMesh per asset and tile, holding every placement of that asset in the tile;
## assets without a placement are not meshed, except the leafless twins of placed trees. Near
## the camera the half-resolution copies cast the shadows; beyond lod_distance they replace the
## full meshes. Returns the triangles drawn by all full instances together.
func _spawn_assets(plan: WorldPlan) -> int:
	var tiles := _transforms_by_tile(plan.placements)
	var placed := SeasonalAssets.with_variants(_only_placed(plan.assets, tiles), plan.assets)
	var lod_folder := asset_folder.path_join(AssetLibrary.LOD_SUBFOLDER)
	var lod_assets := _lod_assets(plan, tiles, lod_folder)
	var meshes := AssetLibrary.load_meshes(
		placed,
		params.voxel_size,
		_sway_opaque_material,
		_sway_emissive_material,
		asset_folder,
		asset_cache_root
	)
	_keep_still(meshes, _opaque_material, _emissive_material)
	var lod_meshes := AssetLibrary.load_meshes(
		lod_assets,
		params.voxel_size * 2.0,
		_lod_opaque_material,
		_lod_emissive_material,
		lod_folder,
		asset_cache_root + AssetLibrary.LOD_CACHE_SUFFIX
	)
	_keep_still(
		lod_meshes,
		make_material(0.0, params.voxel_size * 2.0),
		make_material(WINDOW_EMISSION, params.voxel_size * 2.0)
	)
	_seasonal.remember(meshes, lod_meshes)
	var layers := _asset_layers()
	var triangles := _spawn_tiles(layers, tiles, meshes, lod_meshes)
	_seasonal.apply(layers.near, layers.shadows, layers.far)
	return triangles


## Returns the triangles drawn by all full instances together.
func _spawn_tiles(
	layers: AssetLayers,
	tiles: Dictionary[StringName, Dictionary],
	meshes: Dictionary[StringName, ArrayMesh],
	lod_meshes: Dictionary[StringName, ArrayMesh]
) -> int:
	var triangles := 0
	for asset_name in meshes:
		for tile: Vector2i in tiles.get(asset_name, {}):
			var label := "%s_%d_%d" % [asset_name, tile.x, tile.y]
			var placed_here: Array = tiles[asset_name][tile]
			var near := _multimesh_instance(meshes[asset_name], placed_here, label)
			near.set_meta(&"tile", tile)
			near.set_meta(SeasonalAssets.ASSET_META, asset_name)
			layers.near.add_child(near)
			_add_lod(layers, near, lod_meshes.get(asset_name), placed_here)
			triangles += (
				GenerationStats.count_triangles({Vector3i.ZERO: meshes[asset_name]})
				* placed_here.size()
			)
	return triangles


## Swaps every tree tile in all three layers for its leafless twin, or back; no rebuild.
func set_leafless(leafless: bool) -> void:
	_seasonal.leafless = leafless
	if has_node("Assets"):
		_seasonal.apply($Assets, $AssetShadows, $AssetsFar)


## The half-resolution copies of the placed assets, without those that cast their own shadow.
static func _lod_assets(
	plan: WorldPlan, tiles: Dictionary[StringName, Dictionary], lod_folder: String
) -> Dictionary[StringName, VoxelAsset]:
	var available := AssetLibrary.load_folder(lod_folder, plan.palette)
	var lod_assets := SeasonalAssets.with_variants(_only_placed(available, tiles), available)
	for asset_name in OWN_SHADOW_ASSETS:
		lod_assets.erase(asset_name)
	return lod_assets


func _keep_still(
	meshes: Dictionary[StringName, ArrayMesh], opaque: ShaderMaterial, emissive: ShaderMaterial
) -> void:
	for asset_name in STILL_ASSETS:
		if meshes.has(asset_name):
			AssetLibrary.apply_materials(meshes[asset_name], opaque, emissive)


func _asset_layers() -> AssetLayers:
	var layers := AssetLayers.new()
	layers.near = _container("Assets")
	layers.shadows = _container("AssetShadows")
	layers.far = _container("AssetsFar")
	return layers


## Without a copy the full mesh shows at every distance and casts its own shadow.
func _add_lod(
	layers: AssetLayers, near: MultiMeshInstance3D, lod_mesh: ArrayMesh, placed: Array
) -> void:
	if lod_mesh == null:
		near.cast_shadow = SHADOW_ON
		return
	var shadow := _multimesh_instance(lod_mesh, placed, near.name)
	var far := _multimesh_instance(lod_mesh, placed, near.name)
	shadow.set_meta(SeasonalAssets.ASSET_META, near.get_meta(SeasonalAssets.ASSET_META))
	far.set_meta(SeasonalAssets.ASSET_META, near.get_meta(SeasonalAssets.ASSET_META))
	near.cast_shadow = NO_SHADOW
	shadow.cast_shadow = SHADOWS_ONLY
	far.cast_shadow = SHADOW_ON
	near.visibility_range_end = params.lod_distance
	shadow.visibility_range_end = params.lod_distance
	far.visibility_range_begin = params.lod_distance
	near.visibility_range_end_margin = LOD_RANGE_MARGIN
	shadow.visibility_range_end_margin = LOD_RANGE_MARGIN
	far.visibility_range_begin_margin = LOD_RANGE_MARGIN
	layers.shadows.add_child(shadow)
	layers.far.add_child(far)


static func _only_placed(
	assets: Dictionary[StringName, VoxelAsset], transforms: Dictionary[StringName, Dictionary]
) -> Dictionary[StringName, VoxelAsset]:
	var placed: Dictionary[StringName, VoxelAsset] = {}
	for asset_name in assets:
		if transforms.has(asset_name):
			placed[asset_name] = assets[asset_name]
	return placed


## Asset name → tile → transforms. Turning about the pivot in 90° steps keeps every voxel on
## the world's voxel grid.
func _transforms_by_tile(placements: Array[AssetPlacement]) -> Dictionary[StringName, Dictionary]:
	var tiles: Dictionary[StringName, Dictionary] = {}
	for placement in placements:
		var tile := Vector2i(placement.position.x, placement.position.z) / params.asset_tile_size
		var by_tile: Dictionary = tiles.get_or_add(placement.asset, {})
		var basis := Basis(Vector3.UP, placement.quarter_turns * PI / 2.0)
		var origin := Vector3(placement.position) * params.voxel_size
		by_tile.get_or_add(tile, []).append(Transform3D(basis, origin))
	return tiles


static func _multimesh_instance(
	mesh: ArrayMesh, placed: Array, instance_name: String
) -> MultiMeshInstance3D:
	var multimesh := MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.mesh = mesh
	multimesh.instance_count = placed.size()
	for index in placed.size():
		multimesh.set_instance_transform(index, placed[index])
	var instance := MultiMeshInstance3D.new()
	instance.name = instance_name
	instance.multimesh = multimesh
	return instance
