@tool
class_name WorldGenerator
extends Node3D
## Builds a whole world from its WorldParams: the terrain as region meshes from the voxel grid,
## and the voxel assets (cabin, trees, bushes) placed as instances. Generated children have no owner, so
## they are never saved into the scene.

signal generated(stats: Dictionary)

## Folders whose scripts shape the meshes; their source is part of the cache key.
## Recipes are not listed: they reach the world only through the asset files, which are in
## the key on their own. The host's own map code is added per world, in host_code_sources().
const CODE_FOLDERS: Array[String] = [AddonPaths.VOXEL, AddonPaths.WORLD]
const CODE_EXCLUDED: Array[String] = ["mesh_cache.gd"]
## Agents walk on the terrain but never shape it.
const CODE_EXCLUDED_FOLDERS: Array[String] = [AddonPaths.WORLD + "/agents/"]
## Each terrain region mesh carries its voxel count, so a cached start still knows it.
const VOXEL_COUNT_META := &"voxel_count"
## One voxel thin details (window frames) vanish from a half-resolution shadow copy; placed
## once, these assets cast their own shadow for little cost.
const OWN_SHADOW_ASSETS: Array[StringName] = [&"cabin"]
## Assets that keep still in the wind.
const STILL_ASSETS: Array[StringName] = [&"cabin", &"factory_hall", &"workshop", &"sheep_pen"]
## The village population stays within this square on a streaming map.
const VILLAGE_SIZE_METRES := 100.0

@export var params: WorldParams
@export var use_cache: bool = true
## Asset packs to merge, in order: each a folder of .vxa files plus an optional lod/ subfolder.
## On a name collision the first pack wins (AssetLibrary warns).
@export var asset_folders: Array[String] = [AssetLibrary.ASSET_FOLDER]
@export var asset_cache_root: String = AssetLibrary.CACHE_ROOT
@export_tool_button("Neu generieren") var regenerate_action: Callable = regenerate

var terrain_cache_base: String = MeshCache.DEFAULT_ROOT
var obsolete_cache_roots: Array[String] = MeshCache.OBSOLETE_ROOTS.duplicate()

## The stats of the last generate(); the main scene reads them after the signal has fired.
var last_stats: Dictionary = {}
## The plan of the last generate(), for nodes that place more on the same world.
var last_plan: WorldPlan
var _materials: WorldMaterials
var _seasonal := SeasonalAssets.new()


## Everything the terrain and the asset instances are derived from.
class WorldPlan:
	## The packs `assets` were loaded from; their .vxa bytes key the meshes.
	var asset_folders: Array[String]
	var palette: VoxelPalette
	var blueprint: WorldBlueprint
	var assets: Dictionary[StringName, VoxelAsset]
	var footprints: Dictionary[StringName, int]
	var bounds: Dictionary[StringName, Rect2i]
	var placements: Array[AssetPlacement]
	var placement_area: Rect2i


func _ready() -> void:
	ShaderGlobals.ensure()
	VoxelLog.info("voxel mesher %s" % VoxelMesher.backend_id(), "Generator")
	generate()


func regenerate() -> void:
	generate(true)


func generate(force: bool = false) -> void:
	MeshCache.remove_obsolete_roots(obsolete_cache_roots)
	if not _ensure_materials():
		return
	var start := Time.get_ticks_msec()
	var stats := {"voxels": 0, "from_cache": false}
	var plan := plan_world(params, asset_folders)
	WorldMaterials.apply_palette(plan.palette)
	last_plan = plan
	if params.streaming:
		_start_streaming(plan, start)
		return
	_remove_child_named("WorldStreamer")
	var meshes := _load_or_build(force, stats, plan)
	_materials.water = WorldMaterials.make_water_material(plan.blueprint.flow_map(), params)
	_spawn_chunks(meshes)
	stats.asset_triangles = _spawn_assets(plan)
	GenerationStats.count_into(stats, meshes, plan)
	_finish_generation(stats, start, "world")


## The stats of a finished build go to the log, the field the view reads and the signal.
func _finish_generation(stats: Dictionary, start: int, label: String) -> void:
	stats.seconds = (Time.get_ticks_msec() - start) / 1000.0
	VoxelLog.info("%s ready: %s" % [label, stats], "Generator")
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


## The host's own map code shapes the world too: the params script plus every .gd in its folder
## tree (the blueprint, the terrain, everything of that world type, e.g. demo/world/overworld/).
## Without them an edit to the map code would serve stale terrain meshes from the cache.
static func host_code_sources(world: WorldParams) -> PackedStringArray:
	var script := world.get_script() as GDScript
	if script == null or script.resource_path.is_empty():
		return PackedStringArray()
	return MeshCache.collect_scripts(script.resource_path.get_base_dir())


## The asset key and the palette belong in it too: asset sizes move the placements, and those
## shape the terrain (needle spots, the footpath); the palette gives the terrain its material ids.
## The host's map code is in it as well, so editing the map invalidates the terrain cache.
static func cache_key_for(world: WorldParams, asset_key: String, palette: VoxelPalette) -> String:
	var sources := (
		"%s:%s:%s" % [VoxelMesher.backend_id(), asset_key, AssetLibrary.palette_digest(palette)]
	)
	for path in code_sources():
		sources += (load(path) as GDScript).source_code
	for path in host_code_sources(world):
		sources += _source_of(path)
	return "%s_%x" % [world.cache_key(), hash(sources)]


## Re-read from disk, so a regenerate after a map edit hashes the new source, not a cached one.
static func _source_of(path: String) -> String:
	return FileAccess.get_file_as_string(path)


static func plan_world(world: WorldParams, folders: Array[String]) -> WorldPlan:
	var plan := WorldPlan.new()
	plan.asset_folders = folders
	plan.palette = world.palette()
	plan.blueprint = world.create_blueprint()
	plan.assets = AssetLibrary.load_folders(folders, plan.palette)
	for asset_name in plan.assets:
		var asset := plan.assets[asset_name]
		plan.footprints[asset_name] = AssetPlacer.footprint_of(asset)
		plan.bounds[asset_name] = AssetPlacer.footprint_rect_of(asset)
	_place_for_plan(plan, world)
	return plan


static func _place_for_plan(plan: WorldPlan, world: WorldParams) -> void:
	var size := world.world_size()
	var village_size := ceili(VILLAGE_SIZE_METRES / world.voxel_size)
	if world.streaming and size > village_size:
		var start := (size - village_size) / 2
		plan.placement_area = Rect2i(start, start, village_size, village_size)
		plan.placements = plan.blueprint.place_assets_in(
			plan.footprints, plan.bounds, plan.placement_area
		)
	else:
		plan.placements = plan.blueprint.place_assets(plan.footprints, plan.bounds)


func _load_or_build(
	force: bool, stats: Dictionary, plan: WorldPlan
) -> Dictionary[Vector3i, ArrayMesh]:
	if not use_cache:
		return _build_meshes(stats, plan)
	var asset_key := AssetLibrary.cache_key(asset_folders, params.voxel_size, plan.assets)
	var cache := MeshCache.new(
		cache_key_for(params, asset_key, plan.palette), terrain_cache_base + params.cache_suffix()
	)
	if not force and cache.has_all():
		var cached := cache.load_all()
		if not cached.is_empty():
			stats.from_cache = true
			return _by_chunk_key(cached)
	var meshes := _build_meshes(stats, plan)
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
## False when no params are set: a host provides its own WorldParams, the addon has no default.
func _ensure_materials() -> bool:
	if params == null:
		# In the editor a VoxelWorld instance has not forwarded its params yet; stay quiet there.
		if not Engine.is_editor_hint():
			VoxelLog.error(
				"WorldGenerator.params is not set; assign a WorldParams resource", "Generator"
			)
		return false
	_materials = WorldMaterials.new(params)
	return true


func _build_meshes(stats: Dictionary, plan: WorldPlan) -> Dictionary[Vector3i, ArrayMesh]:
	var build_start := Time.get_ticks_msec()
	var grid := build_grid(plan)
	stats.build_seconds = (Time.get_ticks_msec() - build_start) / 1000.0
	var mesh_start := Time.get_ticks_msec()
	var meshes := _mesh_grid(grid, plan.palette)
	stats.mesh_seconds = (Time.get_ticks_msec() - mesh_start) / 1000.0
	return meshes


static func build_grid(plan: WorldPlan) -> VoxelGrid:
	var grid := VoxelGrid.new()
	plan.blueprint.build_terrain(grid, plan.palette)
	return grid


## Chunks stay the unit of meshing; each worker meshes one region's chunks and joins them.
func _mesh_grid(grid: VoxelGrid, palette: VoxelPalette) -> Dictionary[Vector3i, ArrayMesh]:
	var regions := RegionMeshing.group_by_region(grid.chunk_keys(), params.terrain_region_chunks)
	var keys: Array[Vector3i] = regions.keys()
	var results: Array[Dictionary] = []
	results.resize(keys.size())
	var voxel_size := params.voxel_size
	var region_chunks := params.terrain_region_chunks
	var mesh_one := func(index: int) -> void:
		var chunks: Array[Vector3i] = regions[keys[index]]
		results[index] = RegionMeshing.mesh_region(
			grid, palette, keys[index], chunks, region_chunks, voxel_size
		)
	var task := WorkerThreadPool.add_group_task(mesh_one, keys.size())
	WorkerThreadPool.wait_for_group_task_completion(task)
	var meshes: Dictionary[Vector3i, ArrayMesh] = {}
	for index in keys.size():
		var mesh := VoxelMeshArrays.build_mesh(results[index], null, null)
		if mesh != null:
			mesh.set_meta(VOXEL_COUNT_META, _region_voxel_count(grid, regions[keys[index]]))
			meshes[keys[index]] = mesh
	return meshes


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
				surface, _materials.surface_material(instance.mesh.surface_get_name(surface))
			)
		container.add_child(instance)


## Assets without a placement are not meshed, except the leafless twins of placed trees.
## Returns the triangles drawn by all full instances together.
func _spawn_assets(plan: WorldPlan) -> int:
	var near := _container("Assets")
	var shadows := _container("AssetShadows")
	var far := _container("AssetsFar")
	if plan.placements.is_empty():
		_seasonal.remember({}, {})
		return 0
	var placed_names := {}
	for placement in plan.placements:
		placed_names[placement.asset] = true
	var tiles := load_asset_tiles(plan, placed_names)
	var triangles := tiles.spawn(near, shadows, far, plan.placements)
	_seasonal.apply(near, shadows, far)
	return triangles


## Meshes (or loads from the cache) the full and half-resolution copies of the named assets
## and their leafless twins; an empty selection means every asset.
func load_asset_tiles(plan: WorldPlan, selection: Dictionary) -> AssetTiles:
	var lod_folders := AssetLibrary.lod_folders(asset_folders)
	var lod_available := AssetLibrary.load_folders(lod_folders, plan.palette)
	var tiles := AssetTiles.new()
	tiles.voxel_size = params.voxel_size
	tiles.lod_distance = params.lod_distance
	tiles.wind_sway = params.wind_sway
	tiles.tile_size = (
		params.terrain_region_chunks * VoxelGrid.CHUNK_SIZE
		if params.streaming
		else params.asset_tile_size
	)
	tiles.full = AssetLibrary.load_meshes(
		_selected(plan.assets, selection),
		params.voxel_size,
		_materials.sway_opaque,
		_materials.sway_emissive,
		asset_folders,
		asset_cache_root
	)
	_keep_still(tiles.full, _materials.opaque, _materials.emissive)
	tiles.half = _load_lod_meshes(_selected(lod_available, selection), lod_folders)
	_seasonal.remember(tiles.full, tiles.half)
	return tiles


## The half-resolution copies, without those that cast their own shadow.
func _load_lod_meshes(
	lod_assets: Dictionary[StringName, VoxelAsset], lod_folders: Array[String]
) -> Dictionary[StringName, ArrayMesh]:
	for asset_name in OWN_SHADOW_ASSETS:
		lod_assets.erase(asset_name)
	var meshes := AssetLibrary.load_meshes(
		lod_assets,
		params.voxel_size * 2.0,
		_materials.lod_opaque,
		_materials.lod_emissive,
		lod_folders,
		asset_cache_root + AssetLibrary.LOD_CACHE_SUFFIX
	)
	_keep_still(
		meshes,
		WorldMaterials.make_material(0.0, params.voxel_size * 2.0),
		WorldMaterials.make_material(WorldMaterials.WINDOW_EMISSION, params.voxel_size * 2.0)
	)
	return meshes


## Swaps every tree tile in all three layers for its leafless twin, or back; no rebuild.
func set_leafless(leafless: bool) -> void:
	_seasonal.leafless = leafless
	if has_node("Assets"):
		_seasonal.apply($Assets, $AssetShadows, $AssetsFar)
	if has_node("WorldStreamer"):
		($WorldStreamer as WorldStreamer).apply_season()


## Streaming worlds build no terrain here: a WorldStreamer builds the regions around the
## camera. The plan keeps the village placements for the agents and their walk map.
func _start_streaming(plan: WorldPlan, start: int) -> void:
	for container in ["Chunks", "Assets", "AssetShadows", "AssetsFar", "WorldStreamer"]:
		_remove_child_named(container)
	_materials.water = WorldMaterials.make_water_material(plan.blueprint.flow_map(), params)
	var materials := _materials.make_streamed_materials(params.voxel_size)
	var streamer := WorldStreamer.new()
	streamer.name = "WorldStreamer"
	streamer.setup(
		params,
		load_asset_tiles(plan, _selection_of(plan.blueprint.placeable_assets())),
		materials,
		_seasonal,
		plan.footprints,
		plan.bounds
	)
	add_child(streamer)
	_finish_generation(
		{"streaming": true, "placements": plan.placements.size()}, start, "streaming world"
	)


## The decoded assets stay resident through last_plan; once the agents have started nothing reads them.
func release_voxel_assets() -> void:
	if last_plan != null:
		last_plan.assets.clear()


## An empty list gives an empty selection, which load_asset_tiles reads as every asset.
static func _selection_of(names: Array[StringName]) -> Dictionary:
	var selection := {}
	for asset_name in names:
		selection[asset_name] = true
	return selection


func _remove_child_named(child_name: String) -> void:
	var child := get_node_or_null(child_name)
	if child != null:
		remove_child(child)
		child.free()


func _keep_still(
	meshes: Dictionary[StringName, ArrayMesh], opaque: ShaderMaterial, emissive: ShaderMaterial
) -> void:
	for asset_name in STILL_ASSETS:
		if meshes.has(asset_name):
			AssetLibrary.apply_materials(meshes[asset_name], opaque, emissive)


## The selected assets plus their leafless twins; all of them when nothing is selected.
static func _selected(
	assets: Dictionary[StringName, VoxelAsset], selection: Dictionary
) -> Dictionary[StringName, VoxelAsset]:
	if selection.is_empty():
		return assets.duplicate()
	var chosen: Dictionary[StringName, VoxelAsset] = {}
	for asset_name in assets:
		if selection.has(asset_name):
			chosen[asset_name] = assets[asset_name]
	return SeasonalAssets.with_variants(chosen, assets)
