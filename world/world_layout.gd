@tool
class_name WorldLayout
extends RefCounted
## The composition of ref1_insel.png: dense forest along the back and both sides, an open
## meadow towards the front, the cabin in a clearing right at the forest edge.

const BACK_EDGE := 0.34
const LEFT_EDGE := 0.26
const RIGHT_EDGE := 0.88
const CABIN_DEPTH := 0.4
## Radius of the cabin clearing as a fraction of the island: 70 voxels on the default 960.
const CLEARING_FRACTION := 0.073
## How sharp the edge is: strength runs from 0 to 1 over 1 / EDGE_SHARPNESS of the island.
const EDGE_SHARPNESS := 8.0

var params: DioramaParams
var _edge := FastNoiseLite.new()


func _init(diorama: DioramaParams) -> void:
	params = diorama
	_edge.seed = diorama.world_seed + 31
	_edge.frequency = 0.006
	_edge.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH


## 0 = open meadow, 1 = deep forest; trees grow from 0.5 up.
func forest_strength(x: int, z: int) -> float:
	var size := float(params.island_size)
	var across := x / size
	var depth := z / size
	var nearest := maxf(maxf(BACK_EDGE - depth, LEFT_EDGE - across), across - RIGHT_EDGE)
	nearest += _edge.get_noise_2d(x, z) * params.forest_edge_noise * 0.25
	var strength := clampf(0.5 + nearest * EDGE_SHARPNESS, 0.0, 1.0)
	return strength * _clearing_factor(x, z)


func cabin_position() -> Vector3i:
	return Vector3i(
		params.island_size / 2, params.ground_y, roundi(params.island_size * CABIN_DEPTH)
	)


func clearing_radius() -> int:
	return roundi(params.island_size * CLEARING_FRACTION)


## Fades the forest out around the cabin, so its clearing is meadow and not bare forest floor.
func _clearing_factor(x: int, z: int) -> float:
	var cabin := cabin_position()
	var distance := Vector2(x - cabin.x, z - cabin.z).length()
	var radius := float(clearing_radius())
	return smoothstep(radius, radius * 1.6, distance)
