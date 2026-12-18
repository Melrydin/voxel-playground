@tool
class_name OverworldLayout
extends RefCounted
## The composition of ref3_draufsicht.png: open meadow with the cabin in the middle, forest
## along all four edges, a meandering river on the left running from back to front, and a
## footpath leaving the cabin door towards the front edge.

## From the cabin pivot to the ground in front of its door (CabinRecipe.DOOR_CENTER, front
## wall plus step); the footpath starts there.
const CABIN_DOOR_OFFSET := Vector3i(-12, 0, 35)
const PATH_WIDTH := 30
const PATH_ENTRANCE_WIDTH := 18
const PATH_WIDTH_VARIATION := 7.0
const PATH_FRAY := 3
## Voxels over which the path bends away from the straight line out of the door.
const PATH_BEND_START := 120
const PATH_SWING := 105.0
const PATH_POINT_STEP := 16
## Fraction of the band over which the forest fades into meadow.
const EDGE_SOFTNESS := 0.25
const EDGE_NOISE := 0.35
const CLEARING_RADIUS := 100
const PUDDLE_MIN_DOOR_DISTANCE := 60
const PUDDLE_MIN_SPACING := 32
const RIVER_PERIOD := 0.7
## Voxels of river between two stones, on average.
const STONE_SPACING := 60
const STONE_BANK_CLEARANCE := 8

var params: OverworldParams
var _edge := FastNoiseLite.new()
var _meander := FastNoiseLite.new()
var _path := FastNoiseLite.new()
var _fray := FastNoiseLite.new()


func _init(overworld: OverworldParams) -> void:
	params = overworld
	_configure(_edge, overworld.world_seed + 31, 0.004)
	_configure(_meander, overworld.world_seed + 32, 0.0015)
	_configure(_path, overworld.world_seed + 33, 0.002)
	_configure(_fray, overworld.world_seed + 34, 0.22)


static func _configure(noise: FastNoiseLite, noise_seed: int, frequency: float) -> void:
	noise.seed = noise_seed
	noise.frequency = frequency
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH


func get_column_noises() -> Dictionary:
	return {"edge": _edge, "fray": _fray}


## 0 = open meadow, 1 = deep forest; trees grow densely from 0.5 up.
func forest_strength(x: int, z: int) -> float:
	var size := params.map_size
	var to_edge := mini(mini(x, z), mini(size - 1 - x, size - 1 - z))
	var band := params.forest_band * (1.0 + _edge.get_noise_2d(x, z) * EDGE_NOISE)
	return clampf(0.5 + (band - to_edge) / (params.forest_band * EDGE_SOFTNESS), 0.0, 1.0)


## X of the river axis at depth z, in voxels.
func river_center(z: int) -> float:
	var size := float(params.map_size)
	var phase := z * TAU / (size * RIVER_PERIOD) + params.world_seed * 1.7
	var swing := sin(phase) + _meander.get_noise_1d(z) * 0.5
	return size * params.river_x + swing * params.river_meander


## Signed voxels across the river from its axis; the river runs mostly along z, so the
## horizontal offset stands in for the distance.
func river_offset(x: int, z: int) -> float:
	return x - river_center(z)


func is_river(x: int, z: int) -> bool:
	return absf(river_offset(x, z)) <= params.river_width / 2.0


func cabin_position() -> Vector3i:
	return Vector3i(params.map_size / 2, params.ground_y, params.map_size / 2)


func clearing_radius() -> int:
	return CLEARING_RADIUS


func door() -> Vector3i:
	return cabin_position() + CABIN_DOOR_OFFSET


## X of the path's middle at depth z: straight out of the door, then wandering.
func path_center(z: int) -> float:
	var start := door()
	var bend := smoothstep(start.z, start.z + PATH_BEND_START, z)
	var swing := minf(PATH_SWING, params.map_size * 0.08)
	return start.x + bend * _path.get_noise_1d(z) * swing


func path_half_width(z: int) -> float:
	var opening := smoothstep(0.0, 60.0, z - door().z)
	var width := PATH_WIDTH / 2.0 + _path.get_noise_1d(z + 4000) * PATH_WIDTH_VARIATION
	return lerpf(PATH_ENTRANCE_WIDTH / 2.0, width, opening)


## Positive towards the middle of the trail, negative past its frayed edge.
func path_margin(x: int, z: int, center: float, half_width: float) -> float:
	var margin := half_width - absf(x - center)
	if absf(margin) < PATH_FRAY:
		margin += _fray.get_noise_2d(x, z) * PATH_FRAY
	return margin


func is_on_path(x: int, z: int) -> bool:
	if z < door().z:
		return false
	return path_margin(x, z, path_center(z), path_half_width(z)) >= 0.0


func path_points() -> PackedVector2Array:
	var points := PackedVector2Array()
	for z in range(door().z, params.map_size, PATH_POINT_STEP):
		points.append(Vector2(path_center(z), z))
	return points


## One puddle per stretch of path in the meadow, so they spread out and never overlap.
func puddle_centres() -> Array[Vector2i]:
	var puddles: Array[Vector2i] = []
	var first := door().z + PUDDLE_MIN_DOOR_DISTANCE
	var last := mini(params.map_size - 1, maxi(first, params.map_size - params.forest_band - 1))
	if first > last:
		return puddles
	var rng := RandomNumberGenerator.new()
	rng.seed = params.world_seed * 7919 + 77
	var count := mini(params.puddle_count, 1 + (last - first) / PUDDLE_MIN_SPACING)
	var stretch := float(last - first) / maxi(count, 1)
	var side := -1.0 if rng.randf() < 0.5 else 1.0
	for index in count:
		var z := roundi(first + (index + rng.randf_range(0.2, 0.65)) * stretch)
		var across := rng.randf_range(0.1, 0.48) * side * path_half_width(z)
		puddles.append(Vector2i(roundi(path_center(z) + across), z))
		side = -side
	return puddles


## Stones in the river, each a small cluster around its centre (x, z).
func river_stones() -> Array[Vector2i]:
	var rng := RandomNumberGenerator.new()
	rng.seed = params.world_seed * 6007 + 13
	var reach := maxi(params.river_width / 2 - STONE_BANK_CLEARANCE, 0)
	var stones: Array[Vector2i] = []
	for z in range(STONE_SPACING / 2, params.map_size, STONE_SPACING):
		var along := z + rng.randi_range(-STONE_SPACING / 3, STONE_SPACING / 3)
		var across := rng.randi_range(-reach, reach)
		stones.append(Vector2i(roundi(river_center(along)) + across, along))
	return stones
