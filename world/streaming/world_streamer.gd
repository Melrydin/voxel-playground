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
## Microseconds of spawning after which a frame spawns no more regions or proxies; 0 uses only spawns_per_frame.
## 500 caps the worst 1 km frames without slowing loading (docs/superpowers/results perf-20).
var spawn_budget_us := 500
## What the last _process spawned: region count and microseconds, for per-frame traces.
var last_spawned := 0
var last_spawn_us := 0
## Trial (--face-cull): "count" reports what skipping back-facing terrain directions would save.
var face_cull: StringName = &""
var rings: TerrainRingStream
var forest: ForestStream
var height_field: GPUParticlesCollisionHeightField3D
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
var _collision_finished: Dictionary[Vector2i, RegionResult] = {}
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
	var assets_only := false
	var collision_only := false
	var task_id := -1
	var result: RegionResult

	func run() -> void:
		if assets_only:
			result = RegionResult.new()
			result.region = region
			result.placements = RegionBuild.place_assets(params, footprints, bounds, region)
		else:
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
	if world.terrain_rings > 0:
		_setup_rings(world)


func _setup_rings(world: WorldParams) -> void:
	if not world is OverworldParams or _region_voxels() != TerrainRings.BASE_TILE_VOXELS:
		Log.warn("ignoring terrain rings (requires overworld regions of 8 × 8 chunks)", "Streaming")
		return
	rings = TerrainRingStream.new()
	rings.params = world.duplicate()
	rings.materials = _materials


func _process(_delta: float) -> void:
	if _regions == null:
		return
	if rings != null:
		_advance_rings()
	var priority := _priority_regions()
	_unload_far(priority)
	var wanted := _wanted_regions(priority)
	_collect_finished(wanted)
	_spawn_some(wanted)
	_submit(wanted)
	if rings != null:
		_update_collision(wanted)


func _advance_rings() -> void:
	rings.release_frame_bytes()
	var area := visible_area.merge(prefetch_area) if prefetch_area.has_area() else visible_area
	var radius := Vector2.ONE * view_radius
	area = area.merge(Rect2(focus - radius, radius * 2.0))
	var collision := _collision_area()
	if collision.has_area():
		area = area.merge(collision)
	rings.advance(self, focus, area, max_tasks, spawns_per_frame, spawn_budget_us)


func _exit_tree() -> void:
	for job in _jobs.values():
		WorkerThreadPool.wait_for_task_completion(job.task_id)
	_jobs.clear()
	if forest != null:
		forest.finish()
	if rings != null:
		rings.finish()
		Log.info(
			(
				"ring planning max %.2f ms (worker), peak mesh buffers %d bytes"
				% [rings.planning_us / 1000.0, rings.peak_mesh_bytes]
			),
			"Streaming"
		)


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


# With rings a region only counts once the ring tiles cover it (rings.covers), not when its assets spawn.
func _count_missing(regions: Array[Vector2i]) -> int:
	var missing := 0
	for region in regions:
		missing += int(not _loaded.has(region) or (rings != null and not rings.covers(region)))
	return missing


func _priority_regions() -> Array[Vector2i]:
	var priority := _regions.covering(visible_area)
	var ahead := prefetch_area
	if rings != null:
		var collision := _collision_area()
		if collision.has_area():
			ahead = ahead.merge(collision) if ahead.has_area() else collision
	for region in _regions.covering(ahead):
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
	return (
		not _jobs.is_empty()
		or not _finished.is_empty()
		or (rings != null and rings.busy())
		or (forest != null and forest.busy())
	)


## Swaps the trees of every loaded region to the seasonal state; new regions get it on spawn.
func apply_season() -> void:
	for node in _loaded.values():
		_seasonal.apply(node.get_node("Near"), node.get_node("Shadows"), node.get_node("Far"))
	if forest != null:
		forest.apply_season(_seasonal)


func _region_voxels() -> int:
	return _params.terrain_region_chunks * VoxelGrid.CHUNK_SIZE


func _unload_far(priority: Array[Vector2i]) -> void:
	for region in _regions.to_unload(_loaded.keys(), focus, view_radius):
		if not priority.has(region):
			if forest != null:
				forest.exclude_region(region, _loaded)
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
		_store_finished(job, wanted.has(region))


func _store_finished(job: RegionJob, wanted: bool) -> void:
	if wanted and job.collision_only and _loaded.has(job.region):
		_collision_finished[job.region] = job.result
	elif wanted and not job.collision_only:
		_finished[job.region] = job.result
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
		job.measure = measure and rings == null
		# With rings the ring tiles own the visible terrain, so regions carry assets only. The fine terrain
		# comes back later through _load_collision, and region_shown fires from there, not from _spawn.
		job.assets_only = rings != null
		job.footprints = _footprints.duplicate()
		job.bounds = _bounds.duplicate()
		_submit_job(job)


func _submit_job(job: RegionJob) -> void:
	job.params = _params.duplicate()
	job.task_id = WorkerThreadPool.add_task(job.run)
	_jobs[job.region] = job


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
	if forest != null:
		_spawn_forest(started)
	last_spawn_us = Time.get_ticks_usec() - started


func _spawn_forest(started: int) -> void:
	for spawned in range(last_spawned, spawns_per_frame):
		var elapsed := Time.get_ticks_usec() - started
		if not SpawnBudget.allows(spawned, elapsed, spawn_budget_us, spawns_per_frame):
			return
		if not forest.spawn_ready(self, _loaded, _seasonal):
			return


func _spawn(result: RegionResult) -> void:
	var start := Time.get_ticks_usec() if measure else 0
	var node := Node3D.new()
	node.name = "region_%d_%d" % [result.region.x, result.region.y]
	if rings == null:
		_add_terrain(node, result)
	_add_assets(node, result)
	add_child(node)
	_loaded[result.region] = node
	if forest != null:
		forest.include_region(result.region, _loaded)
	if measure and rings == null:
		result.metrics.spawn_ms = (Time.get_ticks_usec() - start) / 1000.0
		_opaque_directions[result.region] = result.metrics.directions_by_surface.opaque.duplicate()
		_metrics.append(result.metrics)
	if rings == null:
		region_shown.emit(result.region)


func _collision_area() -> Rect2:
	if not is_instance_valid(height_field) or not height_field.visible:
		return Rect2()
	var centre := Vector2(height_field.position.x, height_field.position.z)
	var size := Vector2(height_field.size.x, height_field.size.z)
	return Rect2(centre - size * 0.5, size)


func _update_collision(wanted: Array[Vector2i]) -> void:
	var needed := _regions.covering(_collision_area())
	for region in _loaded:
		var collision := _loaded[region].get_node_or_null("Terrain")
		if collision != null and not needed.has(region):
			_loaded[region].remove_child(collision)
			collision.queue_free()
	for region in _collision_finished.keys():
		if not needed.has(region) or not _loaded.has(region):
			_collision_finished.erase(region)
	for region in needed:
		if wanted.has(region) and _loaded.has(region):
			_load_collision(region)


func _load_collision(region: Vector2i) -> void:
	var node := _loaded[region]
	if node.has_node("Terrain"):
		return
	if _collision_finished.has(region):
		var terrain := _terrain_instance(_collision_finished[region])
		_collision_finished.erase(region)
		terrain.layers = TerrainRingStream.COLLISION_LAYER
		node.add_child(terrain)
		region_shown.emit(region)
	elif not _jobs.has(region) and _jobs.size() < max_tasks:
		var job := RegionJob.new()
		job.region = region
		job.collision_only = true
		_submit_job(job)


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
	return make_terrain_shadow(terrain, _params.terrain_shadow_distance)


static func make_terrain_shadow(terrain: MeshInstance3D, distance: float) -> MeshInstance3D:
	var shadow := MeshInstance3D.new()
	shadow.name = "TerrainShadow"
	shadow.mesh = terrain.mesh
	shadow.position = terrain.position
	for surface in terrain.mesh.get_surface_count():
		shadow.set_surface_override_material(
			surface, terrain.get_surface_override_material(surface)
		)
	shadow.cast_shadow = AssetTiles.SHADOWS_ONLY
	shadow.layers = terrain.layers
	shadow.visibility_range_end = distance
	return shadow
