class_name AgentDirector
extends Node3D
## Owns the overworld's agents: the sheep herd in its pen and the villagers on their rounds.
## Steps them in _physics_process in distance tiers round the camera's focus and hands the
## result to one HerdView and one VillagerCrowd per body type.

const SHEEP_ASSET := &"sheep"
const VILLAGER_BODIES: Array[StringName] = [&"villager_man", &"villager_woman"]
const BAKED_FOLDER := "res://assets/characters/baked"
const AGENT_CACHE_ROOT := "user://voxel_cache_agents"
## In-game hours per real second; far villagers stand at their schedule's current stop.
const HOURS_PER_SECOND := 1.0 / 30.0
const START_HOUR := 8.0
const VILLAGER_SPEED := 1.1
const SHEEP_SPEED := 0.45
const SPATIAL_CELL := 1.0
## Metres round the cabin within which extra villagers get their own short loops.
const VILLAGE_REACH := 25.0
## Weight of the newest step in last_step_ms(), so the perf line shows a steady value.
const STEP_SMOOTHING := 0.05

@export var sheep_count: int = 12
@export var npc_count: int = 2
@export var near_metres: float = 30.0
@export var mid_metres: float = 60.0

var _params: WorldParams
var _walk: WalkMap
var _astar: AStarGrid2D
var _spatial := SpatialHash.new(SPATIAL_CELL)
var _sheep := Herd.new(SHEEP_ASSET)
var _sheep_view: HerdView
var _villagers: Array[Herd] = []
var _crowds: Array[VillagerCrowd] = []
var _walkers: Array[Array] = []
var _schedules: Array[Array] = []
var _focus := Vector2.ZERO
var _frame := 0
var _hour := START_HOUR
var _step_ms := 0.0


func start(plan: DioramaGenerator.WorldPlan, params: WorldParams) -> void:
	_params = params
	var bounds := _bounds_of(plan.assets)
	_walk = _build_walk_map(plan, bounds, params)
	_astar = _walk.to_astar()
	_focus = Vector2.ONE * params.world_size() * params.voxel_size * 0.5
	var home := AgentSpawner.pen_home(plan.placements, bounds, params.voxel_size)
	_sheep.walk_speed = SHEEP_SPEED
	AgentSpawner.spawn_sheep(_sheep, sheep_count, home, _walk, params.world_seed)
	_sheep_view = _make_sheep_view(plan)
	var route := _house_points(plan, bounds)
	for body in VILLAGER_BODIES.size():
		_add_villagers(body, route)
	_sync_views()


func _build_walk_map(
	plan: DioramaGenerator.WorldPlan, bounds: Dictionary[StringName, Rect2i], params: WorldParams
) -> WalkMap:
	if plan.placement_area.has_area():
		return WalkMap.from_area(
			plan.blueprint, plan.placements, bounds, params, plan.placement_area
		)
	return WalkMap.from_world(plan.blueprint, plan.placements, bounds, params)


func set_focus(focus: Vector2) -> void:
	_focus = focus


func last_step_ms() -> float:
	return _step_ms


func sheep() -> Herd:
	return _sheep


func villagers() -> Array[Herd]:
	return _villagers


## The height in metres agents stand at on the ground point (metres).
func ground_at(point: Vector2) -> float:
	return _walk.height_at(point)


func _physics_process(delta: float) -> void:
	if _walk != null:
		step(delta)


func step(delta: float) -> void:
	var start_time := Time.get_ticks_usec()
	_frame += 1
	_hour = fposmod(_hour + delta * HOURS_PER_SECOND, 24.0)
	AgentTiers.assign(_sheep, _focus, near_metres, mid_metres)
	_spatial.rebuild(_sheep.positions)
	AgentSimulation.step_herd(_sheep, _spatial, _walk, delta, _frame, _params.world_seed)
	for body in _villagers.size():
		_step_villagers(body, delta)
	_sync_views()
	var spent := (Time.get_ticks_usec() - start_time) / 1000.0
	_step_ms = spent if _step_ms == 0.0 else lerpf(_step_ms, spent, STEP_SMOOTHING)


func _step_villagers(body: int, delta: float) -> void:
	var herd := _villagers[body]
	AgentTiers.assign(herd, _focus, near_metres, mid_metres)
	for index in herd.size():
		herd.pending[index] += delta
		if (
			not AgentTiers.due(herd.tiers[index], _frame, index)
			and herd.tiers[index] != AgentTiers.FAR
		):
			continue
		var elapsed := herd.pending[index]
		herd.pending[index] = 0.0
		NpcDriver.step(
			herd,
			index,
			_walkers[body][index],
			_schedules[body][index],
			_walk,
			_astar,
			elapsed,
			_hour
		)


func _sync_views() -> void:
	_sheep_view.sync()
	for crowd in _crowds:
		crowd.sync()


func _bounds_of(assets: Dictionary[StringName, VoxelAsset]) -> Dictionary[StringName, Rect2i]:
	var bounds: Dictionary[StringName, Rect2i] = {}
	for asset_name in assets:
		bounds[asset_name] = AssetPlacer.footprint_rect_of(assets[asset_name])
	return bounds


func _make_sheep_view(plan: DioramaGenerator.WorldPlan) -> HerdView:
	var view := HerdView.new()
	view.name = "Sheep"
	view.capacity = maxi(sheep_count, 1)
	add_child(view)
	var meshes := _sheep_meshes(plan)
	view.bind(_sheep, meshes[0], meshes[1], ground_at)
	var size := _params.voxel_size
	view.set_materials(_creature_material(size), _creature_material(size * 2.0))
	return view


## The full and the half-resolution sheep mesh, cached apart from the world's assets, since
## each cache root keeps only its newest key.
func _sheep_meshes(plan: DioramaGenerator.WorldPlan) -> Array[Mesh]:
	var folder := AssetLibrary.ASSET_FOLDER
	var lod_folder := folder.path_join(AssetLibrary.LOD_SUBFOLDER)
	var full: Dictionary[StringName, VoxelAsset] = {SHEEP_ASSET: plan.assets[SHEEP_ASSET]}
	var half: Dictionary[StringName, VoxelAsset] = {
		SHEEP_ASSET: VoxelAssetFile.load_file(lod_folder.path_join("sheep.vxa"), plan.palette)
	}
	var size := _params.voxel_size
	var unused := StandardMaterial3D.new()
	var near := AssetLibrary.load_meshes(full, size, unused, unused, folder, AGENT_CACHE_ROOT)
	var far := AssetLibrary.load_meshes(
		half, size * 2.0, unused, unused, lod_folder, AGENT_CACHE_ROOT + "_lod"
	)
	return [near[SHEEP_ASSET], far[SHEEP_ASSET]]


func _creature_material(voxel_size: float) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = preload("res://voxel/shaders/creature.gdshader")
	material.set_shader_parameter(&"voxel_size", voxel_size)
	material.set_shader_parameter(&"leg_top_m", SheepRecipe.LEG_TOP * _params.voxel_size)
	return material


## The loop round the cabin the first man and woman walk; empty in a world without a cabin.
func _house_points(
	plan: DioramaGenerator.WorldPlan, bounds: Dictionary[StringName, Rect2i]
) -> Array[Vector2]:
	var size := _params.voxel_size
	var cabin := Rect2()
	var door := Vector2.ZERO
	for placement in plan.placements:
		if placement.asset == &"cabin":
			var pivot := Vector2(placement.position.x, placement.position.z) * size
			cabin = WalkMap.turned_rect(bounds[&"cabin"], placement.quarter_turns, pivot, size)
			var offset := DioramaGenerator.CABIN_DOOR_OFFSET
			door = pivot + Vector2(offset.x, offset.z) * size
	if not cabin.has_area():
		return []
	var path := PackedVector2Array()
	if plan.blueprint is OverworldBlueprint:
		for point in (plan.blueprint as OverworldBlueprint).layout.path_points():
			path.append(point * size)
	var pen := AgentSpawner.pen_home(plan.placements, bounds, size).grow(AgentSpawner.PEN_INSET)
	return AgentSpawner.house_points(cabin, door, path, pen, _walk)


func _add_villagers(body: int, route: Array[Vector2]) -> void:
	var herd := Herd.new(VILLAGER_BODIES[body])
	herd.walk_speed = VILLAGER_SPEED
	var walkers: Array[NpcWalker] = []
	var schedules: Array[NpcSchedule] = []
	var count := (npc_count + 1 - body) / 2
	for villager in count:
		var schedule := NpcSchedule.new()
		schedule.stops = _route_for(body, villager, route)
		if schedule.stops.is_empty():
			continue
		herd.add(schedule.stop_point(0), 0.0)
		var walker := NpcWalker.new()
		walker.plan(_astar, _walk, schedule.stop_point(0), schedule.stop_point(0))
		walkers.append(walker)
		schedules.append(schedule)
	_villagers.append(herd)
	_walkers.append(walkers)
	_schedules.append(schedules)
	_crowds.append(_make_crowd(herd))


## The first villager of each body walks the house loop, the woman the other way round and
## from the other end; everyone else gets a short loop of their own.
func _route_for(body: int, villager: int, route: Array[Vector2]) -> Array[Vector3]:
	if villager == 0 and not route.is_empty():
		var points := route.duplicate()
		if body == 1:
			points.reverse()
			var half := points.size() / 2
			points = points.slice(half) + points.slice(0, half)
		return AgentSpawner.with_hours(points)
	var center := Vector2.ONE * _params.world_size() * _params.voxel_size * 0.5
	var salt := villager * VILLAGER_BODIES.size() + body
	return AgentSpawner.random_route(center, VILLAGE_REACH, _walk, _params.world_seed, salt)


func _make_crowd(herd: Herd) -> VillagerCrowd:
	var crowd := VillagerCrowd.new()
	crowd.name = String(herd.species)
	crowd.capacity = maxi(herd.size(), 1)
	add_child(crowd)
	var baked: BakedVillager = load(BAKED_FOLDER.path_join(String(herd.species) + ".res"))
	crowd.bind(herd, baked, ground_at)
	return crowd
