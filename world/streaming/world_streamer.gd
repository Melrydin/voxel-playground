@tool
class_name WorldStreamer
extends Node3D
## Keeps the regions around focus in the scene: builds missing ones on worker threads, spawns
## at most spawns_per_frame finished ones per frame (nearest first) and frees those the focus
## has left. Each region is a Node3D "region_x_z" with its Terrain mesh and the Near, Shadows
## and Far asset layers.

signal region_shown(region: Vector2i)

@export var max_tasks: int = 6
@export var spawns_per_frame: int = 2

## Metres on the ground (x, z).
var focus := Vector2.ZERO
var view_radius := 60.0
var visible_area := Rect2()
var prefetch_area := Rect2()
var tiles: AssetTiles
var _params: WorldParams
var _materials: Dictionary = {}
var _seasonal: SeasonalAssets
var _regions: RegionStreamer
var _footprints: Dictionary[StringName, int] = {}
var _bounds: Dictionary[StringName, Rect2i] = {}
var _jobs: Dictionary[Vector2i, RegionJob] = {}
var _finished: Dictionary[Vector2i, RegionResult] = {}
var _loaded: Dictionary[Vector2i, Node3D] = {}
var _far_materials: Dictionary = {}


## One region's build on a worker thread. It holds its own copies of everything it reads, so
## the streamer can be freed while it runs.
class RegionJob:
	extends RefCounted
	var region: Vector2i
	var params: WorldParams
	var footprints: Dictionary[StringName, int]
	var bounds: Dictionary[StringName, Rect2i]
	var task_id := -1
	var result: RegionResult

	func run() -> void:
		result = RegionBuild.build(params, DefaultPalette.build(), footprints, bounds, region)


## materials maps surface names ("opaque", "emissive", "water") to their materials.
func setup(
	world: WorldParams,
	asset_tiles: AssetTiles,
	materials: Dictionary,
	seasonal: SeasonalAssets,
	footprints: Dictionary[StringName, int] = {},
	bounds: Dictionary[StringName, Rect2i] = {}
) -> void:
	_params = world
	tiles = asset_tiles
	_materials = materials
	_seasonal = seasonal
	_footprints = footprints
	_bounds = bounds
	view_radius = world.view_radius
	var map_metres := world.world_size() * world.voxel_size
	_regions = RegionStreamer.new(_region_voxels() * world.voxel_size, map_metres)
	if focus == Vector2.ZERO:
		focus = Vector2.ONE * map_metres * 0.5


func _process(_delta: float) -> void:
	if _regions == null:
		return
	var priority := _priority_regions()
	_unload_far(priority)
	var wanted := _wanted_regions(priority)
	_collect_finished(wanted)
	_spawn_some(wanted)
	_submit(wanted)


func _exit_tree() -> void:
	for job in _jobs.values():
		WorkerThreadPool.wait_for_task_completion(job.task_id)
	_jobs.clear()


func loaded_regions() -> Array[Vector2i]:
	return _loaded.keys()


## Regions still missing from the camera view and the surrounding prefetch area.
func pending_in_view() -> int:
	if _regions == null:
		return 0
	return _count_missing(_wanted_regions(_priority_regions()))


func pending_visible() -> int:
	if _regions == null:
		return 0
	return _count_missing(_regions.covering(visible_area))


func _count_missing(regions: Array[Vector2i]) -> int:
	var missing := 0
	for region in regions:
		missing += int(not _loaded.has(region))
	return missing


func _priority_regions() -> Array[Vector2i]:
	var priority := _regions.covering(visible_area)
	for region in _regions.covering(prefetch_area):
		if not priority.has(region):
			priority.append(region)
	return priority


func _wanted_regions(priority: Array[Vector2i]) -> Array[Vector2i]:
	var wanted := priority.duplicate()
	for region in _regions.wanted(focus, view_radius):
		if not priority.has(region):
			wanted.append(region)
	return wanted


## Whether builds are running or finished regions wait to be spawned.
func busy() -> bool:
	return not _jobs.is_empty() or not _finished.is_empty()


## Swaps the trees of every loaded region to the seasonal state; new regions get it on spawn.
func apply_season() -> void:
	for node in _loaded.values():
		_seasonal.apply(node.get_node("Near"), node.get_node("Shadows"), node.get_node("Far"))


func _region_voxels() -> int:
	return _params.terrain_region_chunks * VoxelGrid.CHUNK_SIZE


func _unload_far(priority: Array[Vector2i]) -> void:
	for region in _regions.to_unload(_loaded.keys(), focus, view_radius):
		if not priority.has(region):
			_loaded[region].queue_free()
			_loaded.erase(region)


## Only completed tasks are waited for: waiting is what releases them, and it never blocks.
func _collect_finished(wanted: Array[Vector2i]) -> void:
	for region in _jobs.keys():
		var job := _jobs[region]
		if not WorkerThreadPool.is_task_completed(job.task_id):
			continue
		WorkerThreadPool.wait_for_task_completion(job.task_id)
		_jobs.erase(region)
		if wanted.has(region):
			_finished[region] = job.result


func _submit(wanted: Array[Vector2i]) -> void:
	for region in wanted:
		if _jobs.size() >= max_tasks:
			return
		if _loaded.has(region) or _jobs.has(region) or _finished.has(region):
			continue
		var job := RegionJob.new()
		job.region = region
		job.params = _params.duplicate()
		job.footprints = _footprints.duplicate()
		job.bounds = _bounds.duplicate()
		job.task_id = WorkerThreadPool.add_task(job.run)
		_jobs[region] = job


func _spawn_some(wanted: Array[Vector2i]) -> void:
	for region in _finished.keys():
		if not wanted.has(region):
			_finished.erase(region)
	var spawned := 0
	for region in wanted:
		if spawned >= spawns_per_frame:
			return
		if _finished.has(region):
			var result := _finished[region]
			_finished.erase(region)
			_spawn(result)
			spawned += 1


func _spawn(result: RegionResult) -> void:
	var node := Node3D.new()
	node.name = "region_%d_%d" % [result.region.x, result.region.y]
	var terrain := _terrain_instance(result)
	node.add_child(terrain)
	if _params.terrain_shadow_distance > 0.0 and terrain.mesh != null:
		node.add_child(_terrain_shadow(terrain))
	if _params.terrain_lod_distance > 0.0 and terrain.mesh != null:
		_add_far_terrain(node, terrain, result)
	var layers: Array[Node3D] = []
	for layer_name in ["Near", "Shadows", "Far"]:
		var layer := Node3D.new()
		layer.name = layer_name
		node.add_child(layer)
		layers.append(layer)
	tiles.spawn(layers[0], layers[1], layers[2], result.placements)
	_seasonal.apply(layers[0], layers[1], layers[2])
	add_child(node)
	_loaded[result.region] = node
	region_shown.emit(result.region)


func _terrain_instance(result: RegionResult) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.name = "Terrain"
	instance.mesh = VoxelMesher.build_mesh(result.terrain, null, null)
	instance.cast_shadow = AssetTiles.NO_SHADOW
	instance.position = (
		Vector3(result.region.x, 0, result.region.y) * _region_voxels() * _params.voxel_size
	)
	if instance.mesh == null:
		return instance
	for surface in instance.mesh.get_surface_count():
		var material: Material = _materials.get(instance.mesh.surface_get_name(surface))
		if material != null:
			instance.set_surface_override_material(surface, material)
	return instance


## The sun's shadow pass would draw every loaded region; this copy shares the mesh and only
## casts within the distance. It needs the same materials, as their vertex shader runs in that pass.
func _terrain_shadow(terrain: MeshInstance3D) -> MeshInstance3D:
	var shadow := MeshInstance3D.new()
	shadow.name = "TerrainShadow"
	shadow.mesh = terrain.mesh
	shadow.position = terrain.position
	for surface in terrain.mesh.get_surface_count():
		shadow.set_surface_override_material(
			surface, terrain.get_surface_override_material(surface)
		)
	shadow.cast_shadow = AssetTiles.SHADOWS_ONLY
	shadow.visibility_range_end = _params.terrain_shadow_distance
	shadow.visibility_range_end_margin = AssetTiles.LOD_RANGE_MARGIN
	return shadow


## Margins stay zero: with fade off Godot turns them into hysteresis, and a margin on both
## ends leaves a band where neither mesh draws (whole regions went missing at the switch).
## The half-resolution twin takes over beyond terrain_lod_distance and casts no shadow, as the
## shadow copy keeps the fine mesh.
func _add_far_terrain(node: Node3D, terrain: MeshInstance3D, result: RegionResult) -> void:
	terrain.visibility_range_end = _params.terrain_lod_distance
	terrain.visibility_range_end_margin = 0.0
	var far := MeshInstance3D.new()
	far.name = "TerrainFar"
	far.mesh = VoxelMesher.build_mesh(result.terrain_far, null, null)
	if far.mesh == null:
		terrain.visibility_range_end = 0.0
		return
	far.position = terrain.position
	far.cast_shadow = AssetTiles.NO_SHADOW
	far.visibility_range_begin = _params.terrain_lod_distance
	far.visibility_range_begin_margin = 0.0
	if _far_materials.is_empty():
		_far_materials = _make_far_materials()
	for surface in far.mesh.get_surface_count():
		var material: Material = _far_materials.get(far.mesh.surface_get_name(surface))
		if material != null:
			far.set_surface_override_material(surface, material)
	node.add_child(far)


## The shaders find each cube from voxel_size, so the coarse mesh needs twice the size.
func _make_far_materials() -> Dictionary:
	var coarse_size := _params.voxel_size * 2.0
	var materials := {
		"opaque": DioramaGenerator.make_material(0.0, coarse_size),
		"emissive": DioramaGenerator.make_material(DioramaGenerator.WINDOW_EMISSION, coarse_size)
	}
	var water: ShaderMaterial = _materials.get("water")
	if water != null:
		var coarse_water := water.duplicate() as ShaderMaterial
		coarse_water.set_shader_parameter(&"voxel_size", coarse_size)
		materials["water"] = coarse_water
	return materials
