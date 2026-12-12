@tool
class_name CabinRoof
extends RefCounted
## The cabin's hipped roof after ref4: four slopes up to a short ridge, covered in loose slate
## pieces at slightly different heights with patches of moss, and a stone chimney with an
## open flue.

const ROOF_MATERIALS: Array[StringName] = [
	&"roof_shingle", &"roof_shingle_dark", &"slate_light", &"moss", &"moss_light"
]
## Middle of the chimney in x / z, inside the back half of the roof.
const CHIMNEY := Vector2i(14, -8)
const CHIMNEY_SIZE := 8
const CHIMNEY_ABOVE_PEAK := 10
const FLUE_SIZE := 4
const FLUE_DEPTH := 3
## Slate pieces are PIECE x PIECE voxels; each sits up to one voxel higher or lower.
const PIECE := 2
const MOSS_THRESHOLD := 0.15


static func build(building: CabinRecipe) -> void:
	var reach := building.half + Vector2i.ONE * CabinRecipe.OVERHANG
	var jitter: Dictionary[Vector2i, int] = {}
	for z in range(-reach.y, reach.y):
		for x in range(-reach.x, reach.x):
			var piece := Vector2i(floori(x / float(PIECE)), floori(z / float(PIECE)))
			if not jitter.has(piece):
				jitter[piece] = building.rng.randi_range(-1, 1)
			var surface := _surface(x, z, reach, building) + jitter[piece]
			_fill_column(building, Vector3i(x, surface, z))
	_build_chimney(building)


## Highest roof voxel, chimney left out: the ridge plus the largest upward jitter.
static func peak_height(
	half := CabinRecipe.HALF, eave := CabinRecipe.EAVE, slope := CabinRecipe.ROOF_SLOPE
) -> int:
	return _base(half.y + CabinRecipe.OVERHANG - 1, eave, slope) + 1


## Height of the smooth roof at x / z: rises from every edge, so the slopes meet in a hip.
static func _surface(x: int, z: int, reach: Vector2i, building: CabinRecipe) -> int:
	var from_edge := mini(mini(x + reach.x, reach.x - 1 - x), mini(z + reach.y, reach.y - 1 - z))
	return _base(from_edge, building.eave, building.roof_slope)


static func _base(from_edge: int, eave: int, slope: float) -> int:
	return eave - roundi(CabinRecipe.OVERHANG * slope) + roundi(from_edge * slope)


static func _fill_column(building: CabinRecipe, top: Vector3i) -> void:
	var grid := building.grid
	var ids := building.ids
	var bottom := top.y - CabinRecipe.ROOF_THICKNESS - ceili(building.roof_slope) - 1
	for y in range(bottom, top.y):
		grid.set_voxel(Vector3i(top.x, y, top.z), ids[&"roof_shingle_dark"])
	grid.set_voxel(top, _top_id(ids, top, building.rng, building.moss_noise))


static func _top_id(
	ids: Dictionary[StringName, int],
	top: Vector3i,
	rng: RandomNumberGenerator,
	moss_noise: FastNoiseLite
) -> int:
	if moss_noise.get_noise_2d(top.x, top.z) > MOSS_THRESHOLD:
		return ids[&"moss_light"] if rng.randf() < 0.45 else ids[&"moss"]
	var roll := rng.randf()
	if roll < 0.3:
		return ids[&"slate_light"]
	return ids[&"roof_shingle_dark"] if roll > 0.8 else ids[&"roof_shingle"]


## A stone stack from the eave to above the peak, its top hollowed into an open flue.
static func _build_chimney(building: CabinRecipe) -> void:
	var grid := building.grid
	var ids := building.ids
	var half := CHIMNEY_SIZE / 2
	var top := peak_height(building.half, building.eave, building.roof_slope) + CHIMNEY_ABOVE_PEAK
	var low := Vector3i(CHIMNEY.x - half, building.eave, CHIMNEY.y - half)
	var high := Vector3i(CHIMNEY.x + half - 1, top, CHIMNEY.y + half - 1)
	grid.fill_box(low, high, ids[&"foundation_stone"])
	var cap := Vector3i(low.x, top - 1, low.z)
	grid.fill_box(cap, Vector3i(high.x, top, high.z), ids[&"foundation_stone_dark"])
	var flue := FLUE_SIZE / 2
	var flue_low := Vector3i(CHIMNEY.x - flue, top - FLUE_DEPTH + 1, CHIMNEY.y - flue)
	grid.fill_box(flue_low, Vector3i(CHIMNEY.x + flue - 1, top, CHIMNEY.y + flue - 1), 0)
