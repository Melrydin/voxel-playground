@tool
class_name ForestStream
extends RefCounted

var _tiles: AssetTiles
var _region_width: int
var _map_size: int
var _material: ShaderMaterial
var _groups: Dictionary[Vector2i, MeshInstance3D] = {}
var _jobs: Dictionary[int, BuildJob] = {}


class BuildJob:
	extends RefCounted
	var key: Vector2i
	var discarded := false
	var tiles: Array[ForestProxy.TreeTile] = []
	var surfaces: Array[Array] = []

	func run() -> void:
		surfaces = ForestProxy.build_arrays(tiles)


static func create(tiles: AssetTiles, map_size: int) -> ForestStream:
	if (
		tiles.tile_size <= 0
		or ForestProxy.GROUP_WIDTH % tiles.tile_size != 0
		or tiles.lod_distance >= ForestProxy.START_DISTANCE
	):
		Log.warn("forest proxy needs a region width dividing 512 and LOD below 100 m", "Streaming")
		return null
	var stream := ForestStream.new()
	stream._tiles = tiles
	tiles.keep_forest_transforms = true
	stream._region_width = tiles.tile_size
	stream._map_size = map_size
	stream._material = ForestProxy.make_material(tiles)
	return stream


func include_region(region: Vector2i, loaded: Dictionary[Vector2i, Node3D]) -> void:
	var key := _key_for(region)
	var candidates := _complete_group(key, loaded)
	if candidates.is_empty():
		return
	var job := BuildJob.new()
	job.key = key
	for far in candidates:
		job.tiles.append(_copy_tree_tile(far))
	var task_id := WorkerThreadPool.add_task(job.run)
	_jobs[task_id] = job


func spawn_ready(
	parent: Node3D, loaded: Dictionary[Vector2i, Node3D], seasonal: SeasonalAssets
) -> bool:
	for task_id in _jobs.keys():
		if not WorkerThreadPool.is_task_completed(task_id):
			continue
		WorkerThreadPool.wait_for_task_completion(task_id)
		var job := _jobs[task_id]
		_jobs.erase(task_id)
		if job.discarded:
			continue
		var candidates := _complete_group(job.key, loaded)
		if candidates.is_empty():
			continue
		_activate(parent, job.key, candidates, job.surfaces, seasonal)
		return true
	return false


func busy() -> bool:
	return not _jobs.is_empty()


func finish() -> void:
	for task_id in _jobs:
		WorkerThreadPool.wait_for_task_completion(task_id)
	_jobs.clear()


func _activate(
	parent: Node3D,
	key: Vector2i,
	candidates: Array[MultiMeshInstance3D],
	surfaces: Array[Array],
	seasonal: SeasonalAssets
) -> void:
	var proxy := ForestProxy.make_instance(surfaces, _material)
	var winter: ArrayMesh = proxy.get_meta(ForestProxy.LEAFLESS_META)
	var bounds := _group_bounds(candidates, proxy.get_aabb().merge(winter.get_aabb()))
	proxy.name = "Forest_%d_%d" % [key.x, key.y]
	proxy.custom_aabb = bounds
	proxy.visibility_range_begin = ForestProxy.START_DISTANCE
	seasonal.apply_proxy(proxy)
	parent.add_child(proxy)
	_groups[key] = proxy
	_set_ranges(candidates, bounds, ForestProxy.START_DISTANCE)


func exclude_region(region: Vector2i, loaded: Dictionary[Vector2i, Node3D]) -> void:
	var key := _key_for(region)
	# Keep invalidated jobs until the worker can be joined without blocking the drive.
	for job in _jobs.values():
		if job.key == key:
			job.discarded = true
	if not _groups.has(key):
		return
	for member in _members(key):
		_set_ranges(_find_trees(loaded[member]), AABB(), 0.0)
	var proxy := _groups[key]
	proxy.hide()
	proxy.queue_free()
	_groups.erase(key)


func apply_season(seasonal: SeasonalAssets) -> void:
	for proxy: MeshInstance3D in _groups.values():
		seasonal.apply_proxy(proxy)


func _key_for(region: Vector2i) -> Vector2i:
	return ForestProxy.group_key(region * _region_width, ForestProxy.GROUP_WIDTH)


func _members(key: Vector2i) -> Array[Vector2i]:
	@warning_ignore("integer_division")
	var side := ForestProxy.GROUP_WIDTH / _region_width
	var first := key * side
	var limit := ceili(float(_map_size) / _region_width)
	var members: Array[Vector2i] = []
	for z in range(first.y, mini(first.y + side, limit)):
		for x in range(first.x, mini(first.x + side, limit)):
			members.append(Vector2i(x, z))
	return members


func _complete_group(
	key: Vector2i, loaded: Dictionary[Vector2i, Node3D]
) -> Array[MultiMeshInstance3D]:
	var members := _members(key)
	for member in members:
		if not loaded.has(member):
			return []
	var candidates: Array[MultiMeshInstance3D] = []
	for member in members:
		candidates.append_array(_find_trees(loaded[member]))
	return candidates


func _copy_tree_tile(far: MultiMeshInstance3D) -> ForestProxy.TreeTile:
	var tile := ForestProxy.TreeTile.new()
	tile.asset = far.get_meta(SeasonalAssets.ASSET_META)
	var bare: StringName = SeasonalAssets.VARIANTS.get(tile.asset, &"")
	tile.leafless_variant = bare != &""
	tile.crown_bounds = _tiles.half[tile.asset].get_aabb()
	tile.wood_bounds = _tiles.half[bare].get_aabb() if tile.leafless_variant else tile.crown_bounds
	var transforms: Array = far.get_meta(ForestProxy.TRANSFORMS_META)
	tile.transforms.assign(transforms)
	tile.transforms.make_read_only()
	return tile


func _find_trees(region: Node3D) -> Array[MultiMeshInstance3D]:
	var trees: Array[MultiMeshInstance3D] = []
	for far: MultiMeshInstance3D in region.get_node("Far").get_children():
		var asset: StringName = far.get_meta(SeasonalAssets.ASSET_META)
		var group := VegetationPolicy.group_of(asset)
		var bare: StringName = SeasonalAssets.VARIANTS.get(asset, &"")
		if not ForestProxy.accepts(
			group == VegetationPolicy.LARGE_TREE, group == VegetationPolicy.BUILDING
		):
			continue
		if bare == &"" or _tiles.half.has(bare):
			trees.append(far)
	return trees


func _group_bounds(candidates: Array[MultiMeshInstance3D], bounds: AABB) -> AABB:
	for far in candidates:
		var asset: StringName = far.get_meta(SeasonalAssets.ASSET_META)
		var transforms: Array = far.get_meta(ForestProxy.TRANSFORMS_META)
		bounds = bounds.merge(VegetationLayers.tile_bounds(_tiles, asset, transforms))
	return bounds


## All three asset layers and the proxy share a centre so Godot uses the same range reference.
## This moves Near and Shadows sampling to the group centre too, keeping the 70 m handover gapless.
## Ending Far also removes it from the directional shadow pass.
static func _set_ranges(candidates: Array[MultiMeshInstance3D], bounds: AABB, end: float) -> void:
	for far in candidates:
		var region := far.get_parent().get_parent()
		for layer in ["Near", "Shadows"]:
			var instance := region.get_node("%s/%s" % [layer, far.name]) as MultiMeshInstance3D
			instance.custom_aabb = bounds
		far.custom_aabb = bounds
		far.visibility_range_end = end
