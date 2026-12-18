class_name AgentDirector
extends Node3D
## Owns the overworld's agents: the sheep herd in its pen and the villagers on their rounds.
## Steps them in _physics_process in distance tiers round the camera's focus and hands the
## result to one HerdView and one VillagerCrowd per body type.

const SHEEP_ASSET := &"sheep"
## Top of the sheep asset's legs in voxels; creature.gdshader swings everything below leg_top_m.
const SHEEP_LEG_TOP_VOXELS := 6
const DEFAULT_CACHE_ROOT := "user://voxel_cache_agent_meshes"
## In-game hours per real second; far villagers stand at their schedule's current stop.
const HOURS_PER_SECOND := 1.0 / 30.0
const START_HOUR := 8.0
const VILLAGER_SPEED := 1.1
const SHEEP_SPEED := 0.45
const SPATIAL_CELL := 1.0
## Metres round the cabin within which extra villagers get their own short loops.
const VILLAGE_REACH := 25.0
## Weight of the latest physics tick in the performance report.
const STEP_SMOOTHING := 0.05
const CROWD_POPULATION := 256
## Spread near agents over the physics ticks in a large population.
const CROWD_NEAR_INTERVAL := 3
## Keep nearby off-screen agents whose silhouettes or shadows can reach the view.
const CULL_MARGIN_METRES := 6.0

@export var sheep_count: int = 12
@export var npc_count: int = 2
@export var near_metres: float = 30.0
@export var mid_metres: float = 60.0
## The agents' mesh cache root; tests point it elsewhere.
var cache_root: String = DEFAULT_CACHE_ROOT

var _params: WorldParams
var _walk: WalkMap
var _astar: AStarGrid2D
var _spatial := SpatialHash.new(SPATIAL_CELL)
var _sheep := Herd.new(SHEEP_ASSET)
var _sheep_view: HerdView
var _bodies: Array[VillagerBody] = []
var _crowds: Array[VillagerCrowd] = []
var _focus := Vector2.ZERO
var _view_bounds := Rect2()
var _frame := 0
var _hour := START_HOUR
var _step_ms := 0.0
var _view_sync_ms := 0.0


func start(plan: WorldGenerator.WorldPlan, params: WorldParams) -> void:
	_params = params
	_walk = _build_walk_map(plan, params)
	_focus = Vector2.ONE * params.world_size() * params.voxel_size * 0.5
	var home := AgentSpawner.pen_home(plan.placements, plan.bounds, params.voxel_size)
	_sheep.walk_speed = SHEEP_SPEED
	AgentSpawner.spawn_sheep(_sheep, sheep_count, home, _walk, params.world_seed)
	_sheep_view = _make_sheep_view(plan)
	if npc_count > 0:
		_astar = _walk.to_astar()
		var route := _house_points(plan, home)
		var counts := AgentSpawner.split_counts(npc_count, BakedVillager.BODIES.size())
		for body in counts.size():
			_add_villagers(body, counts[body], route)
	_sync_views()


func _build_walk_map(plan: WorldGenerator.WorldPlan, params: WorldParams) -> WalkMap:
	if plan.placement_area.has_area():
		return WalkMap.from_area(
			plan.blueprint, plan.placements, plan.bounds, params, plan.placement_area
		)
	return WalkMap.from_world(plan.blueprint, plan.placements, plan.bounds, params)


func set_focus(focus: Vector2) -> void:
	_focus = focus


func set_view_bounds(bounds: Rect2) -> void:
	_view_bounds = bounds.grow(CULL_MARGIN_METRES) if bounds.has_area() else Rect2()


func last_step_ms() -> float:
	return _step_ms


func last_view_sync_ms() -> float:
	return _view_sync_ms


func sheep() -> Herd:
	return _sheep


func villagers() -> Array[Herd]:
	var herds: Array[Herd] = []
	for body in _bodies:
		herds.append(body.herd)
	return herds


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
	var near_interval := CROWD_NEAR_INTERVAL if sheep_count >= CROWD_POPULATION else 1
	AgentSimulation.step_herd(
		_sheep, _spatial, _walk, delta, _frame, _params.world_seed, near_interval
	)
	var villager_interval := CROWD_NEAR_INTERVAL if npc_count >= CROWD_POPULATION else 1
	for body in _bodies:
		AgentTiers.assign(body.herd, _focus, near_metres, mid_metres)
		body.tick(delta, _frame, villager_interval, _hour, _walk, _astar)
	var simulated_at := Time.get_ticks_usec()
	var spent := (simulated_at - start_time) / 1000.0
	_step_ms = spent if _step_ms == 0.0 else lerpf(_step_ms, spent, STEP_SMOOTHING)
	_update_views()


func _update_views() -> void:
	var start := Time.get_ticks_usec()
	if _has_large_population():
		_sync_crowd_view()
	else:
		_sync_views()
	var spent := (Time.get_ticks_usec() - start) / 1000.0
	_view_sync_ms = lerpf(_view_sync_ms, spent, STEP_SMOOTHING)


## Upload one of the sheep, man and woman buffers each tick to spread the main-thread cost.
func _sync_crowd_view() -> void:
	var layer := _frame % (_crowds.size() + 1)
	if layer == 0:
		_sheep_view.sync(_view_bounds)
	else:
		_crowds[layer - 1].sync(_view_bounds)


func _sync_views() -> void:
	var bounds := _view_bounds if _has_large_population() else Rect2()
	_sheep_view.sync(bounds)
	for crowd in _crowds:
		crowd.sync(bounds)


func _make_sheep_view(plan: WorldGenerator.WorldPlan) -> HerdView:
	var view := HerdView.new()
	view.name = "Sheep"
	view.capacity = maxi(sheep_count, 1)
	add_child(view)
	var meshes := sheep_meshes(plan, _params.voxel_size, cache_root)
	var size := _params.voxel_size
	var coarse := sheep_count >= CROWD_POPULATION
	view.bind(_sheep, meshes[1] if coarse else meshes[0], meshes[1], ground_at, not coarse)
	view.set_materials(
		_creature_material(size * 2.0 if coarse else size), _creature_material(size * 2.0)
	)
	return view


## The full and the half-resolution sheep mesh, cached apart from the world's assets, since
## each cache root keeps only its newest key. Both are keyed by the plan's own asset packs:
## the first pack whose lod/ holds a sheep.vxa provides the half-resolution copy.
static func sheep_meshes(
	plan: WorldGenerator.WorldPlan, voxel_size: float, root: String
) -> Array[Mesh]:
	var lod_folders := AssetLibrary.lod_folders(plan.asset_folders)
	var lod_file := AssetLibrary.find_asset_file(lod_folders, String(SHEEP_ASSET))
	var full: Dictionary[StringName, VoxelAsset] = {SHEEP_ASSET: plan.assets[SHEEP_ASSET]}
	var half: Dictionary[StringName, VoxelAsset] = {
		SHEEP_ASSET: VoxelAssetFile.load_file(lod_file, plan.palette)
	}
	var unused := StandardMaterial3D.new()
	var near := AssetLibrary.load_meshes(full, voxel_size, unused, unused, plan.asset_folders, root)
	var far := AssetLibrary.load_meshes(
		half, voxel_size * 2.0, unused, unused, lod_folders, root + AssetLibrary.LOD_CACHE_SUFFIX
	)
	return [near[SHEEP_ASSET], far[SHEEP_ASSET]]


func _creature_material(voxel_size: float) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = preload("res://addons/voxel_playground/voxel/shaders/creature.gdshader")
	material.set_shader_parameter(&"voxel_size", voxel_size)
	material.set_shader_parameter(&"leg_top_m", SHEEP_LEG_TOP_VOXELS * _params.voxel_size)
	return material


## The loop round the cabin the first man and woman walk; empty in a world without a cabin.
func _house_points(plan: WorldGenerator.WorldPlan, pen_home: Rect2) -> Array[Vector2]:
	var size := _params.voxel_size
	var cabin := Rect2()
	var door := Vector2.ZERO
	for placement in plan.placements:
		if placement.asset == &"cabin":
			var pivot := Vector2(placement.position.x, placement.position.z) * size
			cabin = WalkMap.turned_rect(plan.bounds[&"cabin"], placement.quarter_turns, pivot, size)
			var offset := plan.blueprint.door_offset(placement.asset)
			door = pivot + Vector2(offset.x, offset.y) * size
	if not cabin.has_area():
		return []
	var path := PackedVector2Array()
	for point in plan.blueprint.path_points():
		path.append(point * size)
	var pen := AgentSpawner.pen_keepout(pen_home)
	return AgentSpawner.house_points(cabin, door, path, pen, _walk)


func _add_villagers(body_index: int, count: int, route: Array[Vector2]) -> void:
	var body := VillagerBody.new(BakedVillager.BODIES[body_index], VILLAGER_SPEED)
	for villager in count:
		var schedule := NpcSchedule.new()
		schedule.stops = _route_for(body_index, villager, route)
		body.add(schedule, _walk, _astar)
	_bodies.append(body)
	_crowds.append(_make_crowd(body.herd))


## The first villager of each body walks the house loop, the woman the other way round and
## from the other end; everyone else gets a short loop of their own.
func _route_for(body: int, villager: int, route: Array[Vector2]) -> Array[Vector3]:
	if villager == 0 and not route.is_empty():
		return AgentSpawner.with_hours(AgentSpawner.loop_order(route, body == 1))
	var center := Vector2.ONE * _params.world_size() * _params.voxel_size * 0.5
	var salt := villager * BakedVillager.BODIES.size() + body
	return AgentSpawner.random_route(center, VILLAGE_REACH, _walk, _params.world_seed, salt)


func _make_crowd(herd: Herd) -> VillagerCrowd:
	var crowd := VillagerCrowd.new()
	crowd.name = String(herd.species)
	crowd.capacity = maxi(herd.size(), 1)
	add_child(crowd)
	var baked: BakedVillager = load(BakedVillager.path_of(herd.species))
	crowd.bind(herd, baked, ground_at, npc_count >= CROWD_POPULATION)
	return crowd


func _has_large_population() -> bool:
	return sheep_count + npc_count >= CROWD_POPULATION
