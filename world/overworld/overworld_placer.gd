@tool
class_name OverworldPlacer
## Places the assets on the overworld like ref3: the cabin in the middle, oaks on a jittered
## grid, dense in the forest band and scattered over the meadow, and bushes in between, about
## half of them gathered around the oaks. Nothing stands in the river, on the path or in the
## clearing.
##
## Every decision hangs on the position (WorldHash, ScatterGrid), and overlaps are settled by
## rank among the valid candidates nearby, never by what was placed before. So place_in(area)
## gives exactly the part of the full placement that lies in area. A candidate yields to any
## valid higher-ranked one it overlaps, even one that itself yields; chains thin out a little.

## Share of meadow grid cells that grow an oak; the forest band fills every cell.
const MEADOW_OAK_CHANCE := 0.35
## Trees may touch a little, as their round crowns leave gaps at the edge.
const OVERLAP_FACTOR := 0.8
const RIVER_MARGIN := 6
const BUSH_NEAR_OAK := Vector2i(25, 45)
## Spots a bush cell or an oak tries before it gives up on a bush.
const BUSH_ATTEMPTS := 8
const BUSHES_PER_OAK := 2
## Bush cells per bush_count; the rest of the bushes gather around the oaks.
const MEADOW_BUSH_SHARE := 1.75
## bush_count means bushes on a map this wide; larger maps keep the density.
const BUSH_REFERENCE_MAP := 2000
const CABIN_ASSET := &"cabin"
const HALL_ASSET := &"workshop"
const PEN_ASSET := &"sheep_pen"
const FOREST_RANK := 2 << 31
const MEADOW_RANK := 1 << 31
## WorldHash salts; ScatterGrid takes three from its base.
const SALT_FOREST_GRID := 21
const SALT_MEADOW_GRID := 24
const SALT_MEADOW_CHANCE := 30
const SALT_PICK := 31
const SALT_TURN := 32
const SALT_NEAR_COUNT := 33
const SALT_RANK := 34
const SALT_BUSH_CELL := 100
const SALT_NEAR_BUSH := 300


class Placing:
	var params: OverworldParams
	var layout: OverworldLayout
	var footprints: Dictionary[StringName, int]
	var hall_area: Rect2i
	var pen_area: Rect2i
	## The largest reach of any oak or bush.
	var reach: int


class Candidate:
	var asset: StringName
	var spot: Vector3i
	var reach: int
	var rank: int

	func _init(asset_name: StringName, at: Vector3i, asset_reach: int, rank_value: int) -> void:
		asset = asset_name
		spot = at
		reach = asset_reach
		rank = rank_value

	func overlaps(other: Candidate) -> bool:
		var distance := Vector2(spot.x - other.spot.x, spot.z - other.spot.z).length()
		return distance < (reach + other.reach) * OVERLAP_FACTOR


static func place(
	params: OverworldParams,
	layout: OverworldLayout,
	footprints: Dictionary[StringName, int],
	hall: Rect2i = Rect2i(),
	pen: Rect2i = Rect2i()
) -> Array[AssetPlacement]:
	var whole := Rect2i(0, 0, params.map_size, params.map_size)
	return place_in(params, layout, footprints, whole, hall, pen)


## The placements whose pivot lies in area.
static func place_in(
	params: OverworldParams,
	layout: OverworldLayout,
	footprints: Dictionary[StringName, int],
	area: Rect2i,
	hall: Rect2i = Rect2i(),
	pen: Rect2i = Rect2i()
) -> Array[AssetPlacement]:
	var placing := _make_placing(params, layout, footprints, hall, pen)
	var placed := _landmarks(placing)
	var oak_margin := _oak_margin(placing)
	var oak_candidates := _oak_candidates(placing, area.grow(oak_margin + 2 * placing.reach))
	var oaks := _winners(oak_candidates, area.grow(oak_margin), placing.reach)
	var bush_candidates := _bush_candidates(placing, oaks, area.grow(2 * placing.reach))
	for candidate in oaks + _winners(bush_candidates, area, placing.reach):
		placed.append(_placement(placing, candidate))
	return placed.filter(
		func(placement: AssetPlacement) -> bool:
			return area.has_point(Vector2i(placement.position.x, placement.position.z))
	)


## How far beyond the area oaks must be decided: a bush in the area yields to bush candidates
## up to 2 R away; each of those tried earlier spots across its whole bush cell (or both sides
## of its oak) before it settled; and each tried spot is checked against oaks up to 2 R away.
static func _oak_margin(placing: Placing) -> int:
	var attempt_spread := maxi(_bush_cell_size(placing.params), 2 * BUSH_NEAR_OAK.y + 2)
	return 2 * placing.reach + attempt_spread + 2 * placing.reach


static func _make_placing(
	params: OverworldParams,
	layout: OverworldLayout,
	footprints: Dictionary[StringName, int],
	hall: Rect2i,
	pen: Rect2i
) -> Placing:
	var placing := Placing.new()
	placing.params = params
	placing.layout = layout
	placing.footprints = footprints
	placing.reach = 1
	for asset in _available(placing, AssetPlacer.OAKS + AssetPlacer.BUSHES):
		placing.reach = maxi(placing.reach, footprints[asset])
	placing.hall_area = _landmark_area(placing, placing.params.factory_hall_offset, hall)
	placing.pen_area = _landmark_area(placing, placing.params.sheep_pen_offset, pen)
	return placing


static func _landmarks(placing: Placing) -> Array[AssetPlacement]:
	var placed: Array[AssetPlacement] = []
	var cabin := placing.layout.cabin_position()
	if placing.footprints.has(CABIN_ASSET):
		placed.append(AssetPlacement.new(CABIN_ASSET, cabin, 0))
	if placing.hall_area.has_area():
		var offset := placing.params.factory_hall_offset
		placed.append(AssetPlacement.new(HALL_ASSET, cabin + Vector3i(offset.x, 0, offset.y), 0))
	if placing.pen_area.has_area():
		var offset := placing.params.sheep_pen_offset
		placed.append(AssetPlacement.new(PEN_ASSET, cabin + Vector3i(offset.x, 0, offset.y), 0))
	return placed


## Where a landmark at offset from the cabin stands; empty when it is left out or would
## not fit beside the cabin, river and path.
static func _landmark_area(placing: Placing, offset: Vector2i, footprint: Rect2i) -> Rect2i:
	if offset == Vector2i.ZERO or not footprint.has_area():
		return Rect2i()
	var spot := placing.layout.cabin_position() + Vector3i(offset.x, 0, offset.y)
	var area := Rect2i(footprint.position + Vector2i(spot.x, spot.z), footprint.size)
	var size := placing.params.map_size
	if not Rect2i(0, 0, size, size).encloses(area) or _obstructs_landmarks(placing, area):
		return Rect2i()
	return area


static func _obstructs_landmarks(placing: Placing, area: Rect2i) -> bool:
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


## Valid oak spots of both grids in area: the forest grid fills the band, the meadow grid
## thins out the rest. Forest oaks outrank meadow oaks.
static func _oak_candidates(placing: Placing, area: Rect2i) -> Array[Candidate]:
	var params := placing.params
	var forest := ScatterGrid.new(
		params.world_seed,
		SALT_FOREST_GRID,
		params.forest_oak_spacing,
		params.forest_oak_spacing / 3
	)
	var meadow := ScatterGrid.new(
		params.world_seed, SALT_MEADOW_GRID, params.oak_spacing, params.oak_spacing / 3
	)
	return _grid_oaks(placing, forest, area, true) + _grid_oaks(placing, meadow, area, false)


static func _grid_oaks(
	placing: Placing, grid: ScatterGrid, area: Rect2i, forest: bool
) -> Array[Candidate]:
	var oaks := _available(placing, AssetPlacer.OAKS)
	var found: Array[Candidate] = []
	if oaks.is_empty():
		return found
	var seed_value := placing.params.world_seed
	for cell in grid.cells_in(area):
		var flat := grid.spot(cell)
		if (placing.layout.forest_strength(flat.x, flat.y) >= 0.5) != forest:
			continue
		if (
			not forest
			and WorldHash.unit(seed_value, cell.x, cell.y, SALT_MEADOW_CHANCE) >= MEADOW_OAK_CHANCE
		):
			continue
		var spot := Vector3i(flat.x, placing.params.ground_y, flat.y)
		var asset := _pick(placing, oaks, spot)
		if _is_valid(placing, asset, spot):
			var rank := (FOREST_RANK if forest else MEADOW_RANK) + grid.priority(cell)
			found.append(Candidate.new(asset, spot, placing.footprints[asset], rank))
	return found


## Candidates in decide_area that no valid higher-ranked candidate overlaps.
static func _winners(
	candidates: Array[Candidate], decide_area: Rect2i, reach: int
) -> Array[Candidate]:
	var buckets := _buckets(candidates, reach)
	var winners: Array[Candidate] = []
	for candidate in candidates:
		if not decide_area.has_point(Vector2i(candidate.spot.x, candidate.spot.z)):
			continue
		if not _outranked(candidate, buckets, reach):
			winners.append(candidate)
	return winners


static func _outranked(
	candidate: Candidate, buckets: Dictionary[Vector2i, Array], reach: int
) -> bool:
	for other: Candidate in _nearby(candidate.spot, buckets, reach):
		if other != candidate and other.rank > candidate.rank and other.overlaps(candidate):
			return true
	return false


## Bucketed by twice the largest reach, so every overlap partner sits in the 3 × 3 buckets around.
static func _buckets(candidates: Array[Candidate], reach: int) -> Dictionary[Vector2i, Array]:
	var buckets: Dictionary[Vector2i, Array] = {}
	for candidate in candidates:
		var key := _bucket_of(candidate.spot, reach)
		if not buckets.has(key):
			buckets[key] = []
		buckets[key].append(candidate)
	return buckets


static func _bucket_of(spot: Vector3i, reach: int) -> Vector2i:
	var size := 2.0 * reach
	return Vector2i(floori(spot.x / size), floori(spot.z / size))


static func _nearby(spot: Vector3i, buckets: Dictionary[Vector2i, Array], reach: int) -> Array:
	var key := _bucket_of(spot, reach)
	var nearby := []
	for dz in range(-1, 2):
		for dx in range(-1, 2):
			nearby.append_array(buckets.get(key + Vector2i(dx, dz), []))
	return nearby


## A bush from every meadow cell and up to BUSHES_PER_OAK around every oak; each takes its
## first attempt that is valid and clear of the oaks.
static func _bush_candidates(
	placing: Placing, oaks: Array[Candidate], area: Rect2i
) -> Array[Candidate]:
	var found: Array[Candidate] = []
	if _available(placing, AssetPlacer.BUSHES).is_empty() or placing.params.bush_count <= 0:
		return found
	var oak_buckets := _buckets(oaks, placing.reach)
	found.append_array(_cell_bushes(placing, oak_buckets, area))
	found.append_array(_near_oak_bushes(placing, oaks, oak_buckets, area))
	return found


static func _bush_cell_size(params: OverworldParams) -> int:
	return maxi(
		1, roundi(BUSH_REFERENCE_MAP / sqrt(maxf(params.bush_count, 1) / MEADOW_BUSH_SHARE))
	)


static func _cell_bushes(
	placing: Placing, oak_buckets: Dictionary[Vector2i, Array], area: Rect2i
) -> Array[Candidate]:
	var size := _bush_cell_size(placing.params)
	var found: Array[Candidate] = []
	var low := Vector2i(
		floori(float(area.position.x) / size), floori(float(area.position.y) / size)
	)
	var high := Vector2i(floori(float(area.end.x - 1) / size), floori(float(area.end.y - 1) / size))
	for z in range(low.y, high.y + 1):
		for x in range(low.x, high.x + 1):
			var origin := Vector2i(x, z) * size
			var spots := PackedVector2Array()
			for attempt in BUSH_ATTEMPTS:
				var salt := SALT_BUSH_CELL + attempt * 2
				spots.append(
					Vector2(
						(
							origin.x
							+ WorldHash.range_int(
								placing.params.world_seed, x, z, salt, 0, size - 1
							)
						),
						(
							origin.y
							+ WorldHash.range_int(
								placing.params.world_seed, x, z, salt + 1, 0, size - 1
							)
						)
					)
				)
			_add_first_fitting_bush(placing, oak_buckets, spots, area, found)
	return found


static func _near_oak_bushes(
	placing: Placing, oaks: Array[Candidate], oak_buckets: Dictionary[Vector2i, Array], area: Rect2i
) -> Array[Candidate]:
	var found: Array[Candidate] = []
	var seed_value := placing.params.world_seed
	for oak in oaks:
		var count := WorldHash.range_int(
			seed_value, oak.spot.x, oak.spot.z, SALT_NEAR_COUNT, 0, BUSHES_PER_OAK
		)
		for index in count:
			var spots := PackedVector2Array()
			for attempt in BUSH_ATTEMPTS:
				var salt := SALT_NEAR_BUSH + (index * BUSH_ATTEMPTS + attempt) * 2
				var distance := WorldHash.range_int(
					seed_value, oak.spot.x, oak.spot.z, salt, BUSH_NEAR_OAK.x, BUSH_NEAR_OAK.y
				)
				var angle := WorldHash.unit(seed_value, oak.spot.x, oak.spot.z, salt + 1) * TAU
				var offset := Vector2(distance, 0).rotated(angle).round()
				spots.append(Vector2(oak.spot.x, oak.spot.z) + offset)
			_add_first_fitting_bush(placing, oak_buckets, spots, area, found)
	return found


static func _add_first_fitting_bush(
	placing: Placing,
	oak_buckets: Dictionary[Vector2i, Array],
	spots: PackedVector2Array,
	area: Rect2i,
	found: Array[Candidate]
) -> void:
	var bushes := _available(placing, AssetPlacer.BUSHES)
	for flat in spots:
		var spot := Vector3i(roundi(flat.x), placing.params.ground_y, roundi(flat.y))
		var asset := _pick(placing, bushes, spot)
		var rank := WorldHash.hash_int(placing.params.world_seed, spot.x, spot.z, SALT_RANK)
		var bush := Candidate.new(asset, spot, placing.footprints[asset], rank)
		if _is_valid(placing, asset, spot) and not _touches_any(bush, oak_buckets, placing.reach):
			if area.has_point(Vector2i(spot.x, spot.z)):
				found.append(bush)
			return


static func _touches_any(
	candidate: Candidate, buckets: Dictionary[Vector2i, Array], reach: int
) -> bool:
	for other: Candidate in _nearby(candidate.spot, buckets, reach):
		if other.overlaps(candidate):
			return true
	return false


static func _pick(placing: Placing, family: Array[StringName], spot: Vector3i) -> StringName:
	var index := WorldHash.range_int(
		placing.params.world_seed, spot.x, spot.z, SALT_PICK, 0, family.size() - 1
	)
	return family[index]


static func _placement(placing: Placing, candidate: Candidate) -> AssetPlacement:
	var turns := WorldHash.range_int(
		placing.params.world_seed, candidate.spot.x, candidate.spot.z, SALT_TURN, 0, 3
	)
	return AssetPlacement.new(candidate.asset, candidate.spot, turns)


## On the map, off the river and path, out of the clearing and the landmarks' areas.
static func _is_valid(placing: Placing, asset: StringName, spot: Vector3i) -> bool:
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
	for landmark in [placing.hall_area, placing.pen_area]:
		if landmark.has_area() and landmark.grow(reach).has_point(Vector2i(spot.x, spot.z)):
			return false
	return true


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
