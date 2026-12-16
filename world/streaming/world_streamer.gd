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
var measure := false
## Microseconds of spawning after which a frame spawns no further region; 0 uses only spawns_per_frame.
## 500 caps the worst 1 km frames without slowing loading (docs/superpowers/results perf-20).
var spawn_budget_us := 500
## What the last _process spawned: region count and microseconds, for per-frame traces.
var last_spawned := 0
var last_spawn_us := 0
## Trial (--face-cull): "count" reports what skipping back-facing terrain directions would save.
var face_cull: StringName = &""
var _metrics: Array[Dictionary] = []
var _discarded := 0
var _params: WorldParams
var _materials: Dictionary = {}
var _seasonal: SeasonalAssets
var _regions: RegionStreamer
var _footprints: Dictionary[StringName, int] = {}
var _bounds: Dictionary[StringName, Rect2i] = {}
var _jobs: Dictionary[Vector2i, RegionJob] = {}
var _finished: Dictionary[Vector2i, RegionResult] = {}
var _loaded: Dictionary[Vector2i, Node3D] = {}
var _opaque_directions: Dictionary[Vector2i, Array] = {}


## One region's build on a worker thread. It holds its own copies of everything it reads, so
## the streamer can be freed while it runs.
class RegionJob:
	extends RefCounted
	var region: Vector2i
	var params: WorldParams
	var footprints: Dictionary[StringName, int]
	var bounds: Dictionary[StringName, Rect2i]
	var measure := false
	var task_id := -1
	var result: RegionResult

	func run() -> void:
		result = RegionBuild.build(
			params, DefaultPalette.build(), footprints, bounds, region, measure
		)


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


func take_metrics() -> Array[Dictionary]:
	var records := _metrics
	_metrics = []
	return records


func region_counts() -> Dictionary:
	return {
		"loaded": _loaded.size(),
		"visible_requested": _regions.covering(visible_area).size() if _regions != null else 0,
		"pending": pending_in_view(),
		"discarded": _discarded,
	}


## For --face-cull=count: over the loaded regions in view, the opaque rectangles the camera could
## skip because they face away, and the surface calls splitting them by direction would add.
func face_cull_stats(camera: Camera3D) -> Dictionary:
	var stats := {"mode": face_cull, "regions": 0, "rects": 0, "culled": 0, "extra_draws": 0}
	for region in _regions.covering(visible_area):
		if not _loaded.has(region) or not _opaque_directions.has(region):
			continue
		var counts := _opaque_directions[region]
		var terrain := _loaded[region].get_node_or_null("Terrain") as MeshInstance3D
		var effect := DirectionalTerrain.rejection(
			counts, DirectionalTerrain.main_mask(camera, terrain)
		)
		stats.regions += 1
		stats.rects += counts.reduce(func(sum: int, count: int) -> int: return sum + count, 0)
		stats.culled += effect.culled
		stats.extra_draws += effect.extra_draws
	return stats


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
			_opaque_directions.erase(region)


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
		elif measure:
			_discarded += 1


func _submit(wanted: Array[Vector2i]) -> void:
	for region in wanted:
		if _jobs.size() >= max_tasks:
			return
		if _loaded.has(region) or _jobs.has(region) or _finished.has(region):
			continue
		var job := RegionJob.new()
		job.region = region
		job.measure = measure
		job.params = _params.duplicate()
		job.footprints = _footprints.duplicate()
		job.bounds = _bounds.duplicate()
		job.task_id = WorkerThreadPool.add_task(job.run)
		_jobs[region] = job


func _spawn_some(wanted: Array[Vector2i]) -> void:
	for region in _finished.keys():
		if not wanted.has(region):
			_finished.erase(region)
			if measure:
				_discarded += 1
	var started := Time.get_ticks_usec()
	last_spawned = 0
	for region in wanted:
		var elapsed := Time.get_ticks_usec() - started
		if not SpawnBudget.allows(last_spawned, elapsed, spawn_budget_us, spawns_per_frame):
			break
		if _finished.has(region):
			var result := _finished[region]
			_finished.erase(region)
			_spawn(result)
			last_spawned += 1
	last_spawn_us = Time.get_ticks_usec() - started


func _spawn(result: RegionResult) -> void:
	var start := Time.get_ticks_usec() if measure else 0
	var node := Node3D.new()
	node.name = "region_%d_%d" % [result.region.x, result.region.y]
	_add_terrain(node, result)
	_add_assets(node, result)
	add_child(node)
	_loaded[result.region] = node
	if measure:
		result.metrics.spawn_ms = (Time.get_ticks_usec() - start) / 1000.0
		_opaque_directions[result.region] = result.metrics.directions_by_surface.opaque.duplicate()
		_metrics.append(result.metrics)
	region_shown.emit(result.region)


func _add_terrain(node: Node3D, result: RegionResult) -> void:
	var mesh_start := Time.get_ticks_usec() if measure else 0
	var terrain := _terrain_instance(result)
	if measure:
		result.metrics.mesh_ms = (Time.get_ticks_usec() - mesh_start) / 1000.0
	node.add_child(terrain)
	if _params.terrain_shadow_distance > 0.0 and terrain.mesh != null:
		node.add_child(_terrain_shadow(terrain))


func _add_assets(node: Node3D, result: RegionResult) -> void:
	var layers: Array[Node3D] = []
	for layer_name in ["Near", "Shadows", "Far"]:
		var layer := Node3D.new()
		layer.name = layer_name
		node.add_child(layer)
		layers.append(layer)
	var asset_start := Time.get_ticks_usec() if measure else 0
	tiles.spawn(layers[0], layers[1], layers[2], result.placements)
	if measure:
		result.metrics.assets_ms = (Time.get_ticks_usec() - asset_start) / 1000.0
	_seasonal.apply(layers[0], layers[1], layers[2])


func _terrain_instance(result: RegionResult) -> MeshInstance3D:
	var origin := (
		Vector3(result.region.x, 0, result.region.y) * _region_voxels() * _params.voxel_size
	)
	return make_terrain_instance(result.terrain, origin, _materials)


static func make_terrain_instance(
	arrays: Dictionary, origin: Vector3, materials: Dictionary
) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.name = "Terrain"
	instance.mesh = VoxelMeshArrays.build_mesh(arrays, null, null)
	instance.cast_shadow = AssetTiles.NO_SHADOW
	instance.position = origin
	if instance.mesh == null:
		return instance
	for surface in instance.mesh.get_surface_count():
		var material: Material = materials.get(instance.mesh.surface_get_name(surface))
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
	return shadow
