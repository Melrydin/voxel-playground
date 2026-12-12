@tool
class_name OverworldPlacer
## Places the assets on the overworld like ref3: the cabin in the middle, oaks on a jittered
## grid, dense in the forest band and scattered over the meadow, and bushes in between, half of
## them gathered around the oaks. Nothing stands in the river, on the path or in the clearing.

## Share of meadow grid cells that grow an oak; the forest band fills every cell.
const MEADOW_OAK_CHANCE := 0.35
## Trees may touch a little, as their round crowns leave gaps at the edge.
const OVERLAP_FACTOR := 0.8
const RIVER_MARGIN := 6
const BUSH_NEAR_OAK := Vector2i(25, 45)
const MAX_ATTEMPTS := 60
const HALL_ASSET := &"workshop"


class Placing:
	var params: OverworldParams
	var layout: OverworldLayout
	var footprints: Dictionary[StringName, int]
	var rng := RandomNumberGenerator.new()
	var placed: Array[AssetPlacement] = []
	var hall_area: Rect2i


static func place(
	params: OverworldParams,
	layout: OverworldLayout,
	footprints: Dictionary[StringName, int],
	hall: Rect2i = Rect2i()
) -> Array[AssetPlacement]:
	var placing := Placing.new()
	placing.params = params
	placing.layout = layout
	placing.footprints = footprints
	placing.rng.seed = params.world_seed * 104729 + 11
	if footprints.has(&"cabin"):
		placing.placed.append(AssetPlacement.new(&"cabin", layout.cabin_position(), 0))
	_place_hall(placing, hall)
	_place_oak_grid(placing, params.forest_oak_spacing, true)
	_place_oak_grid(placing, params.oak_spacing, false)
	_place_bushes(placing)
	return placing.placed


static func _place_hall(placing: Placing, footprint: Rect2i) -> void:
	var offset := placing.params.factory_hall_offset
	if offset == Vector2i.ZERO or not footprint.has_area():
		return
	var spot := placing.layout.cabin_position() + Vector3i(offset.x, 0, offset.y)
	var area := Rect2i(footprint.position + Vector2i(spot.x, spot.z), footprint.size)
	var size := placing.params.map_size
	if not Rect2i(0, 0, size, size).encloses(area) or _hall_obstructs_landmarks(placing, area):
		return
	placing.hall_area = area
	placing.placed.append(AssetPlacement.new(HALL_ASSET, spot, 0))


static func _hall_obstructs_landmarks(placing: Placing, area: Rect2i) -> bool:
	var layout := placing.layout
	var cabin := layout.cabin_position()
	var cabin_reach: int = placing.footprints.get(&"cabin", 0)
	var cabin_area := Rect2i(cabin.x, cabin.z, 1, 1).grow(cabin_reach)
	if cabin_reach > 0 and area.intersects(cabin_area):
		return true
	var river_half_width := placing.params.river_width / 2.0 + RIVER_MARGIN
	var path_start := layout.door().z
	for z in range(area.position.y, area.end.y):
		if _crosses_strip(area, layout.river_center(z), river_half_width):
			return true
		if z >= path_start:
			var path_half_width := layout.path_half_width(z) + OverworldLayout.PATH_FRAY
			if _crosses_strip(area, layout.path_center(z), path_half_width):
				return true
	return false


static func _crosses_strip(area: Rect2i, center: float, half_width: float) -> bool:
	return area.position.x < center + half_width and area.end.x > center - half_width


static func _available(placing: Placing, family: Array[StringName]) -> Array[StringName]:
	return family.filter(func(asset: StringName) -> bool: return placing.footprints.has(asset))


## One jittered grid pass: the forest pass fills the band, the meadow pass thins out the rest.
static func _place_oak_grid(placing: Placing, spacing: int, forest: bool) -> void:
	var oaks := _available(placing, AssetPlacer.OAKS)
	if oaks.is_empty():
		return
	for z in range(spacing / 2, placing.params.map_size, spacing):
		for x in range(spacing / 2, placing.params.map_size, spacing):
			var spot := _jittered(placing, x, z, spacing / 3)
			var in_forest := placing.layout.forest_strength(spot.x, spot.z) >= 0.5
			if in_forest != forest:
				continue
			if not forest and placing.rng.randf() >= MEADOW_OAK_CHANCE:
				continue
			_try_add(placing, oaks[placing.rng.randi_range(0, oaks.size() - 1)], spot)


static func _jittered(placing: Placing, x: int, z: int, jitter: int) -> Vector3i:
	return Vector3i(
		x + placing.rng.randi_range(-jitter, jitter),
		placing.params.ground_y,
		z + placing.rng.randi_range(-jitter, jitter)
	)


static func _place_bushes(placing: Placing) -> void:
	var bushes := _available(placing, AssetPlacer.BUSHES)
	if bushes.is_empty():
		return
	var oaks := placing.placed.filter(
		func(placement: AssetPlacement) -> bool: return String(placement.asset).begins_with("oak")
	)
	for index in placing.params.bush_count:
		var asset := bushes[placing.rng.randi_range(0, bushes.size() - 1)]
		var near_oak := index % 2 == 0 and not oaks.is_empty()
		for attempt in MAX_ATTEMPTS:
			var spot := _bush_spot(placing, oaks, near_oak)
			if _try_add(placing, asset, spot):
				break


static func _bush_spot(placing: Placing, oaks: Array, near_oak: bool) -> Vector3i:
	var size := placing.params.map_size
	if not near_oak:
		return Vector3i(
			placing.rng.randi_range(0, size - 1),
			placing.params.ground_y,
			placing.rng.randi_range(0, size - 1)
		)
	var oak: AssetPlacement = oaks[placing.rng.randi_range(0, oaks.size() - 1)]
	var distance := placing.rng.randi_range(BUSH_NEAR_OAK.x, BUSH_NEAR_OAK.y)
	var offset := Vector2(distance, 0).rotated(placing.rng.randf() * TAU)
	return oak.position + Vector3i(roundi(offset.x), 0, roundi(offset.y))


static func _try_add(placing: Placing, asset: StringName, spot: Vector3i) -> bool:
	if not _fits(placing, asset, spot):
		return false
	placing.placed.append(AssetPlacement.new(asset, spot, placing.rng.randi_range(0, 3)))
	return true


static func _fits(placing: Placing, asset: StringName, spot: Vector3i) -> bool:
	var reach: int = placing.footprints.get(asset, 0)
	var size := placing.params.map_size
	if spot.x < reach or spot.z < reach or spot.x > size - reach or spot.z > size - reach:
		return false
	if _touches_water_or_path(placing, spot, reach):
		return false
	var cabin := placing.layout.cabin_position()
	var keep_out := placing.layout.clearing_radius() + reach
	if Vector2(spot.x - cabin.x, spot.z - cabin.z).length() < keep_out:
		return false
	return not _overlaps(placing, spot, reach)


## The river and path bend slowly, so checking the footprint's front, middle and back row is
## enough to keep the whole crown off them.
static func _touches_water_or_path(placing: Placing, spot: Vector3i, reach: int) -> bool:
	var layout := placing.layout
	var river_clear := placing.params.river_width / 2.0 + RIVER_MARGIN + reach
	for z in [spot.z - reach, spot.z, spot.z + reach]:
		if absf(layout.river_offset(spot.x, z)) < river_clear:
			return true
		var path_clear := layout.path_half_width(z) + OverworldLayout.PATH_FRAY + reach
		if z >= layout.door().z and absf(spot.x - layout.path_center(z)) < path_clear:
			return true
	return false


static func _overlaps(placing: Placing, spot: Vector3i, reach: int) -> bool:
	if (
		placing.hall_area.has_area()
		and placing.hall_area.grow(reach).has_point(Vector2i(spot.x, spot.z))
	):
		return true
	for other in placing.placed:
		if other.asset == HALL_ASSET:
			continue
		var other_reach: int = placing.footprints.get(other.asset, 0)
		var distance := Vector2(spot.x - other.position.x, spot.z - other.position.z).length()
		if distance < (reach + other_reach) * OVERLAP_FACTOR:
			return true
	return false
