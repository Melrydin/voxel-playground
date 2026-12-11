@tool
class_name HallContext
extends RefCounted
## Shared state of one hall build: target grid, material ids, densities, randomness.

var grid: VoxelGrid
var hall_seed: int
var moss_density := 0.35
var ivy_density := 0.4
var origin: Vector3i
var ids: Dictionary[StringName, int] = {}
var rng := RandomNumberGenerator.new()
var moss_noise := FastNoiseLite.new()


func _init(
	target: VoxelGrid, palette: VoxelPalette, hall_origin: Vector3i, seed_value: int
) -> void:
	grid = target
	hall_seed = seed_value
	origin = hall_origin
	rng.seed = seed_value * 7919 + 17
	moss_noise.seed = seed_value + 11
	moss_noise.frequency = 0.05
	moss_noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	for material in palette.materials:
		ids[material.name] = palette.id_of(material.name)


func id(material_name: StringName) -> int:
	return ids[material_name]


## Deterministic 0..99 roll for pattern cells, independent of build order.
func cell_roll(a: int, b: int) -> int:
	var bits := a * 73856093 ^ b * 19349663 ^ hall_seed * 83492791
	return absi((bits ^ (bits >> 13)) * 1274126177 >> 7) % 100


func set_local(position: Vector3i, material_name: StringName) -> void:
	grid.set_voxel(origin + position, ids[material_name])
