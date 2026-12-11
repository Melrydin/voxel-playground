@tool
class_name DioramaGenerator
extends Node3D
## Builds the whole diorama: the terrain as chunk meshes from the voxel grid, and the voxel
## assets (cabin, trees, bushes) placed as instances. Generated children have no owner, so
## they are never saved into the scene.

signal generated(stats: Dictionary)

const SHADER := preload("res://voxel/voxel.gdshader")
const WINDOW_EMISSION := 3.0
## From the cabin pivot to the ground in front of its door (CabinRecipe.DOOR_CENTER, front
## wall plus step); the footpath starts there.
const CABIN_DOOR_OFFSET := Vector3i(-12, 0, 35)
const PATH_WIDTH := 12
## Folders whose scripts shape the meshes; their source is part of the cache key.
## Recipes are not listed: they reach the world only through the asset files, which are in
## the key on their own.
const CODE_FOLDERS: Array[String] = ["res://voxel", "res://world"]
const CODE_EXCLUDED: Array[String] = ["mesh_cache.gd"]
## Each terrain chunk mesh carries its voxel count, so a cached start still knows it.
const VOXEL_COUNT_META := &"voxel_count"
const SHADOWS_ONLY := GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
const NO_SHADOW := GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
const SHADOW_ON := GeometryInstance3D.SHADOW_CASTING_SETTING_ON
## One voxel thin details (window frames) vanish from a half-resolution shadow copy; placed
## once, these assets cast their own shadow for little cost.
const OWN_SHADOW_ASSETS: Array[StringName] = [&"cabin"]

@export var params: DioramaParams
@export var use_cache: bool = true
@export var asset_folder: String = AssetLibrary.ASSET_FOLDER
@export var asset_cache_root: String = AssetLibrary.CACHE_ROOT
@export_tool_button("Neu generieren") var regenerate_action: Callable = regenerate

## The stats of the last generate(); the main scene reads them after the signal has fired.
var last_stats: Dictionary = {}
var _opaque_material: ShaderMaterial
var _emissive_material: ShaderMaterial


## Everything the terrain and the asset instances are derived from.
class WorldPlan:
	var palette: VoxelPalette
	var layout: WorldLayout
	var assets: Dictionary[StringName, VoxelAsset]
	var placements: Array[AssetPlacement]
	var asset_key: String
	var path_rect: Rect2i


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
	var meshes := _load_or_build(force, stats, plan)
	_spawn_chunks(meshes)
	stats.asset_triangles = _spawn_assets(plan)
	stats.voxels = _count_chunk_voxels(meshes)
	stats.asset_voxels = _count_asset_voxels(plan)
	stats.cubes = stats.voxels + stats.asset_voxels
	stats.chunks = meshes.size()
	stats.placements = plan.placements.size()
	stats.triangles = _count_triangles(meshes)
	stats.seconds = (Time.get_ticks_msec() - start) / 1000.0
	Log.info("diorama ready: %s" % stats, "Generator")
	last_stats = stats
	generated.emit(stats)


static func code_sources() -> PackedStringArray:
	var paths := PackedStringArray()
	for folder in CODE_FOLDERS:
		for file in DirAccess.get_files_at(folder):
			if file.ends_with(".gd") and not CODE_EXCLUDED.has(file):
				paths.append(folder.path_join(file))
	return paths


## The asset key belongs in it too: asset sizes move the placements, and those shape the
## terrain (needle spots, the footpath).
static func cache_key_for(diorama: DioramaParams, asset_key: String) -> String:
	var sources := asset_key
	for path in code_sources():
		sources += (load(path) as GDScript).source_code
	return "%s_%x" % [diorama.cache_key(), hash(sources)]


static func plan_world(diorama: DioramaParams, folder: String) -> WorldPlan:
	var plan := WorldPlan.new()
	plan.palette = DefaultPalette.build()
	plan.layout = WorldLayout.new(diorama)
	plan.assets = AssetLibrary.load_folder(folder, plan.palette)
	var footprints: Dictionary[StringName, int] = {}
	for asset_name in plan.assets:
		footprints[asset_name] = AssetPlacer.footprint_of(plan.assets[asset_name])
	plan.placements = AssetPlacer.place(diorama, plan.layout, footprints)
	plan.asset_key = AssetLibrary.cache_key(folder, diorama.voxel_size, plan.assets)
	var door := plan.layout.cabin_position() + CABIN_DOOR_OFFSET
	var length := diorama.island_size - door.z
	plan.path_rect = Rect2i(door.x - PATH_WIDTH / 2, door.z, PATH_WIDTH, length)
	return plan


func _load_or_build(
	force: bool, stats: Dictionary, plan: WorldPlan
) -> Dictionary[Vector3i, ArrayMesh]:
	var cache := MeshCache.new(cache_key_for(params, plan.asset_key))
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


func _ensure_materials() -> void:
	if _opaque_material != null:
		return
	_opaque_material = make_material(0.0)
	_emissive_material = make_material(WINDOW_EMISSION)


static func make_material(emission_energy: float) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = SHADER
	if emission_energy > 0.0:
		material.set_shader_parameter(&"emission_energy", emission_energy)
	return material


func _build_meshes(stats: Dictionary, plan: WorldPlan) -> Dictionary[Vector3i, ArrayMesh]:
	var build_start := Time.get_ticks_msec()
	var grid := build_grid(params, plan)
	stats.build_seconds = (Time.get_ticks_msec() - build_start) / 1000.0
	var mesh_start := Time.get_ticks_msec()
	var meshes := _mesh_grid(grid, plan.palette)
	stats.mesh_seconds = (Time.get_ticks_msec() - mesh_start) / 1000.0
	return meshes


static func build_grid(diorama: DioramaParams, plan: WorldPlan) -> VoxelGrid:
	var grid := VoxelGrid.new()
	TerrainBuilder.build(grid, plan.palette, diorama, plan.layout, plan.placements, plan.path_rect)
	return grid


func _mesh_grid(grid: VoxelGrid, palette: VoxelPalette) -> Dictionary[Vector3i, ArrayMesh]:
	var keys := grid.chunk_keys()
	var results: Array[Dictionary] = []
	results.resize(keys.size())
	var noise_seed := params.world_seed
	var voxel_size := params.voxel_size
	var mesh_one := func(index: int) -> void:
		results[index] = VoxelMesher.build_chunk_arrays(
			grid, palette, keys[index], noise_seed, voxel_size
		)
	var task := WorkerThreadPool.add_group_task(mesh_one, keys.size())
	WorkerThreadPool.wait_for_group_task_completion(task)
	var meshes: Dictionary[Vector3i, ArrayMesh] = {}
	for index in keys.size():
		var mesh := VoxelMesher.build_mesh(results[index], null, null)
		if mesh != null:
			mesh.set_meta(VOXEL_COUNT_META, grid.chunk_voxel_count(keys[index]))
			meshes[keys[index]] = mesh
	return meshes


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
	var chunk_length := VoxelGrid.CHUNK_SIZE * params.voxel_size
	for key in meshes:
		var instance := MeshInstance3D.new()
		instance.name = MeshCache.chunk_name(key)
		instance.mesh = meshes[key]
		instance.position = Vector3(key) * chunk_length
		for surface in instance.mesh.get_surface_count():
			var is_glow: bool = instance.mesh.surface_get_name(surface) == "emissive"
			instance.set_surface_override_material(
				surface, _emissive_material if is_glow else _opaque_material
			)
		container.add_child(instance)


## One MultiMesh per asset chunk mesh, holding every placement of that asset; assets without
## a placement (the factory hall) are neither meshed nor loaded. The half-resolution copies
## cast the shadows, so the full meshes do not. Returns the triangles drawn by all full
## instances together.
func _spawn_assets(plan: WorldPlan) -> int:
	var transforms := _transforms_by_asset(plan.placements)
	var placed := _only_placed(plan.assets, transforms)
	var lod_folder := asset_folder.path_join(AssetLibrary.LOD_SUBFOLDER)
	var lod_assets := _only_placed(AssetLibrary.load_folder(lod_folder, plan.palette), transforms)
	for asset_name in OWN_SHADOW_ASSETS:
		lod_assets.erase(asset_name)
	var parts := AssetLibrary.load_meshes(
		placed,
		params.voxel_size,
		_opaque_material,
		_emissive_material,
		asset_folder,
		asset_cache_root
	)
	var lod_parts := AssetLibrary.load_meshes(
		lod_assets,
		params.voxel_size * 2.0,
		_opaque_material,
		_emissive_material,
		lod_folder,
		asset_cache_root + AssetLibrary.LOD_CACHE_SUFFIX
	)
	_fill_multimeshes(_container("AssetShadows"), lod_parts, transforms, SHADOWS_ONLY)
	var assets := _container("Assets")
	var triangles := _fill_multimeshes(assets, parts, transforms, NO_SHADOW)
	for instance in assets.get_children():
		if not lod_parts.has(String(instance.name).rsplit("_", true, 1)[0]):
			(instance as MultiMeshInstance3D).cast_shadow = SHADOW_ON
	return triangles


static func _only_placed(
	assets: Dictionary[StringName, VoxelAsset], transforms: Dictionary[StringName, Array]
) -> Dictionary[StringName, VoxelAsset]:
	var placed: Dictionary[StringName, VoxelAsset] = {}
	for asset_name in assets:
		if transforms.has(asset_name):
			placed[asset_name] = assets[asset_name]
	return placed


## Returns the triangles drawn by all instances together.
static func _fill_multimeshes(
	container: Node3D,
	parts: Dictionary[StringName, Array],
	transforms: Dictionary[StringName, Array],
	shadow: GeometryInstance3D.ShadowCastingSetting
) -> int:
	var triangles := 0
	for asset_name in parts:
		var placed: Array = transforms.get(asset_name, [])
		for index in parts[asset_name].size():
			var part: Dictionary = parts[asset_name][index]
			var instance := _multimesh_instance(part, placed, "%s_%d" % [asset_name, index])
			instance.cast_shadow = shadow
			container.add_child(instance)
			triangles += _count_triangles({Vector3i.ZERO: part.mesh}) * placed.size()
	return triangles


## Turning about the pivot in 90° steps keeps every voxel on the world's voxel grid.
func _transforms_by_asset(placements: Array[AssetPlacement]) -> Dictionary[StringName, Array]:
	var transforms: Dictionary[StringName, Array] = {}
	for placement in placements:
		if not transforms.has(placement.asset):
			transforms[placement.asset] = []
		var basis := Basis(Vector3.UP, placement.quarter_turns * PI / 2.0)
		var origin := Vector3(placement.position) * params.voxel_size
		transforms[placement.asset].append(Transform3D(basis, origin))
	return transforms


static func _multimesh_instance(
	part: Dictionary, placed: Array, instance_name: String
) -> MultiMeshInstance3D:
	var multimesh := MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.mesh = part.mesh
	multimesh.instance_count = placed.size()
	var offset := Transform3D(Basis(), part.offset)
	for index in placed.size():
		multimesh.set_instance_transform(index, placed[index] * offset)
	var instance := MultiMeshInstance3D.new()
	instance.name = instance_name
	instance.multimesh = multimesh
	return instance


static func _count_chunk_voxels(meshes: Dictionary[Vector3i, ArrayMesh]) -> int:
	var total := 0
	for mesh: ArrayMesh in meshes.values():
		total += mesh.get_meta(VOXEL_COUNT_META, 0)
	return total


static func _count_asset_voxels(plan: WorldPlan) -> int:
	var per_asset: Dictionary[StringName, int] = {}
	var total := 0
	for placement in plan.placements:
		if not per_asset.has(placement.asset):
			var asset := plan.assets[placement.asset]
			per_asset[placement.asset] = asset.grid.drawn_voxel_count(asset.palette)
		total += per_asset[placement.asset]
	return total


static func _count_triangles(meshes: Dictionary[Vector3i, ArrayMesh]) -> int:
	var total := 0
	for mesh: ArrayMesh in meshes.values():
		for surface in mesh.get_surface_count():
			total += mesh.surface_get_array_index_len(surface) / 3
	return total
