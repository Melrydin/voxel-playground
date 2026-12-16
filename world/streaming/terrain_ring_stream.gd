@tool
class_name TerrainRingStream
extends RefCounted
## Worker jobs own their input until joined. Staged meshes stay hidden, including their
## shadow instances, until the entire transition can publish in one main-thread step.

const VISUAL_LAYER := 1 << 18
const COLLISION_LAYER := 1 << 19

var params: OverworldParams
var materials: Dictionary
var lower := false
var peak_mesh_bytes := 0
var planning_us := 0

var _generation := 0
var _plan: TerrainRingPlan
var _planning := -1
var _request := Rect2i()
var _focus_cell := Vector2i(-1, -1)
var _groups: Array[TileTransition] = []
var _queue: Array[Vector3i] = []
var _group_of: Dictionary[Vector3i, TileTransition] = {}
var _jobs: Array[BuildJob] = []
var _visible: Dictionary[Vector3i, Node3D] = {}
var _staged: Dictionary[Vector3i, Node3D] = {}
var _seams: Dictionary[Vector3i, TerrainSeam.Plan] = {}
var _mesh_bytes := 0
var _retired_bytes := 0


class BuildJob:
	extends RefCounted

	var params: OverworldParams
	var plan: TerrainSeam.Plan
	var key: Vector3i
	var generation: int
	var task: int
	var built: Dictionary

	func run() -> void:
		built = FarRegionBuild.build(params, key, plan)


func advance(
	host: Node3D, focus: Vector2, area: Rect2, limit: int, spawns: int, budget: int
) -> void:
	_collect_plan(focus)
	if _should_request(focus, area):
		_request_plan(focus, area)
	_collect_meshes(host, spawns, budget)
	_publish_ready(area)
	_submit(limit)


func busy() -> bool:
	return _planning >= 0 or not _groups.is_empty() or not _jobs.is_empty()


func covers(region: Vector2i) -> bool:
	for level in params.terrain_rings + 1:
		if _visible.has(Vector3i(region.x >> level, level, region.y >> level)):
			return true
	return false


func finish() -> void:
	if _planning >= 0:
		WorkerThreadPool.wait_for_task_completion(_planning)
		_planning = -1
	for job in _jobs:
		WorkerThreadPool.wait_for_task_completion(job.task)
	_jobs.clear()


func release_frame_bytes() -> void:
	# Nodes owned their ArrayMesh references. Godot releases the backing buffers on its own
	# schedule; there is no application-side pool or reuse of retired mesh RIDs.
	_retired_bytes = 0


func _should_request(focus: Vector2, area: Rect2) -> bool:
	if _planning >= 0:
		return false
	var edge := TerrainRings.BASE_TILE_VOXELS * params.voxel_size
	var cell := Vector2i((focus / (edge * 0.5)).floor())
	if not _groups.is_empty():
		# Let ordinary movement finish its transition. A jump past its footprint
		# gives the new view priority instead.
		return not _request.intersects(_snap_area(area))
	return cell != _focus_cell or _request_area(area) != _request


func _snap_area(area: Rect2) -> Rect2i:
	var edge := TerrainRings.BASE_TILE_VOXELS * params.voxel_size
	var bounds := Rect2(Vector2.ZERO, Vector2.ONE * params.map_size * params.voxel_size)
	var clipped := area.intersection(bounds)
	var start := Vector2i((clipped.position / edge).floor())
	var end := Vector2i((clipped.end / edge).ceil())
	return Rect2i(start, end - start)


func _request_area(area: Rect2) -> Rect2i:
	# Leave one root ahead of the visible request so movement can enter the next root
	# while workers are occupied with the current detail swap.
	var margin_voxels := TerrainRings.BASE_TILE_VOXELS << mini(params.terrain_rings, 3)
	var margin := margin_voxels * params.voxel_size
	return _snap_area(area.grow(margin))


func _request_plan(focus: Vector2, area: Rect2) -> void:
	_clear_staging()
	_request = _request_area(area)
	var edge := TerrainRings.BASE_TILE_VOXELS * params.voxel_size
	_focus_cell = Vector2i((focus / (edge * 0.5)).floor())
	_generation += 1
	_plan = TerrainRingPlan.new()
	_plan.generation = _generation
	_plan.params = params.duplicate()
	_plan.focus = focus
	_plan.area = Rect2(Vector2(_request.position) * edge, Vector2(_request.size) * edge)
	_plan.lower = lower
	_plan.previous = _seams.duplicate()
	_planning = WorkerThreadPool.add_task(_plan.run)


func _clear_staging() -> void:
	for node in _staged.values():
		_retire(node)
	_staged.clear()
	_groups.clear()
	_queue.clear()
	_group_of.clear()


func _collect_plan(focus: Vector2) -> void:
	if _planning < 0 or not WorkerThreadPool.is_task_completed(_planning):
		return
	WorkerThreadPool.wait_for_task_completion(_planning)
	_planning = -1
	planning_us = maxi(planning_us, _plan.planning_us)
	_groups = _plan.groups
	_queue_plan(focus)
	_plan = null


func _queue_plan(focus: Vector2) -> void:
	for group in _groups:
		for key in group.plans:
			_queue.append(key)
			_group_of[key] = group
	_queue.sort_custom(
		func(first: Vector3i, second: Vector3i) -> bool:
			return _distance(first, focus) < _distance(second, focus)
	)


func _distance(key: Vector3i, focus: Vector2) -> float:
	var edge := (TerrainRings.BASE_TILE_VOXELS << key.y) * params.voxel_size
	var start := Vector2(key.x, key.z) * edge
	return focus.distance_squared_to(focus.clamp(start, start + Vector2.ONE * edge))


func _submit(limit: int) -> void:
	while not _queue.is_empty() and _jobs.size() < limit:
		var job := BuildJob.new()
		job.key = _queue.pop_front()
		job.params = params.duplicate()
		job.generation = _group_of[job.key].generation
		job.plan = _group_of[job.key].plans[job.key]
		job.task = WorkerThreadPool.add_task(job.run)
		_jobs.append(job)


func _collect_meshes(host: Node3D, spawns: int, budget: int) -> void:
	var start := Time.get_ticks_usec()
	var spawned := 0
	for job in _jobs.duplicate():
		if not WorkerThreadPool.is_task_completed(job.task):
			continue
		var elapsed := Time.get_ticks_usec() - start
		if (
			job.generation == _generation
			and not SpawnBudget.allows(spawned, elapsed, budget, spawns)
		):
			continue
		WorkerThreadPool.wait_for_task_completion(job.task)
		_jobs.erase(job)
		if _stage(host, job):
			spawned += 1


func _stage(host: Node3D, job: BuildJob) -> bool:
	var group := _group_of.get(job.key) as TileTransition
	if group == null or not group.accept(job.key, job.generation, _generation):
		return false
	var node := Node3D.new()
	node.hide()
	var terrain := WorldStreamer.make_terrain_instance(
		job.built.terrain, job.built.origin, materials
	)
	terrain.layers = VISUAL_LAYER
	node.add_child(terrain)
	if params.terrain_shadow_distance > 0.0 and terrain.mesh != null:
		node.add_child(WorldStreamer.make_terrain_shadow(terrain, params.terrain_shadow_distance))
	var bytes := _buffer_bytes(terrain.mesh)
	node.set_meta(&"bytes", bytes)
	_mesh_bytes += bytes
	peak_mesh_bytes = maxi(peak_mesh_bytes, _mesh_bytes + _retired_bytes)
	host.add_child(node)
	_staged[job.key] = node
	return true


func _publish_ready(area: Rect2) -> void:
	for group in _groups.duplicate():
		if not group.is_complete(_generation, params.map_size):
			continue
		if _touches_area(group.leaving, area):
			# The camera has turned back into a root this plan would unload.
			# Its old tiles and their neighbours must remain a coherent cover.
			_discard_group(group)
		else:
			_publish(group)


func _discard_group(group: TileTransition) -> void:
	for key in group.plans:
		_retire(_staged[key])
		_staged.erase(key)
		_group_of.erase(key)
	_groups.erase(group)


func _touches_area(keys: Array[Vector3i], area: Rect2) -> bool:
	for key in keys:
		var edge := (TerrainRings.BASE_TILE_VOXELS << key.y) * params.voxel_size
		if Rect2(Vector2(key.x, key.z) * edge, Vector2.ONE * edge).intersects(area):
			return true
	return false


func _publish(group: TileTransition) -> void:
	for key in group.outgoing:
		_retire(_visible[key])
		_visible.erase(key)
		_seams.erase(key)
	for key in group.plans:
		var node := _staged[key]
		_staged.erase(key)
		_group_of.erase(key)
		_visible[key] = node
		_seams[key] = group.plans[key]
		node.show()
	_groups.erase(group)


func _retire(node: Node3D) -> void:
	var bytes: int = node.get_meta(&"bytes")
	_retired_bytes += bytes
	_mesh_bytes -= bytes
	node.hide()
	node.queue_free()


static func _buffer_bytes(mesh: ArrayMesh) -> int:
	if mesh == null:
		return 0
	var total := 0
	for surface in mesh.get_surface_count():
		var format := mesh.surface_get_format(surface)
		var count := mesh.surface_get_array_len(surface)
		var vertex_stride := RenderingServer.mesh_surface_get_format_vertex_stride(format, count)
		vertex_stride += RenderingServer.mesh_surface_get_format_normal_tangent_stride(
			format, count
		)
		vertex_stride += RenderingServer.mesh_surface_get_format_attribute_stride(format, count)
		var index_stride := RenderingServer.mesh_surface_get_format_index_stride(format, count)
		total += vertex_stride * count + index_stride * mesh.surface_get_array_index_len(surface)
	return total
