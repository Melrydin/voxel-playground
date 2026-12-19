@tool
class_name OverworldBushes
## Bush spots of the overworld: one per meadow cell and a few around every oak. Each takes its
## first attempt that is valid and clear of the oaks. Random draws follow the position, so a
## tile gets the same bushes as the full map.

const BUSH_NEAR_OAK := Vector2i(25, 45)
## Spots a bush cell or an oak tries before it gives up on a bush.
const BUSH_ATTEMPTS := 8
const BUSHES_PER_OAK := 2
## Bush cells per bush_count; the rest of the bushes gather around the oaks.
const MEADOW_BUSH_SHARE := 1.75
## bush_count means bushes on a map this wide; larger maps keep the density.
const BUSH_REFERENCE_MAP := 2000
const SALT_BUSH_CELL := 100
const SALT_NEAR_BUSH := 300
const SALT_NEAR_COUNT := 33
const SALT_RANK := 34


## A bush from every meadow cell and up to BUSHES_PER_OAK around every oak; each takes its
## first attempt that is valid and clear of the oaks.
static func candidates(
	placing: OverworldPlacer.Placing, oaks: Array[OverworldPlacer.Candidate], area: Rect2i
) -> Array[OverworldPlacer.Candidate]:
	var found: Array[OverworldPlacer.Candidate] = []
	if (
		OverworldPlacer.available(placing, PlaygroundParams.BUSHES).is_empty()
		or placing.params.bush_count <= 0
	):
		return found
	var oak_buckets := OverworldPlacer.buckets(oaks, placing.reach)
	found.append_array(_cell_bushes(placing, oak_buckets, area))
	found.append_array(_near_oak_bushes(placing, oaks, oak_buckets, area))
	return found


static func cell_size(params: OverworldParams) -> int:
	return maxi(
		1, roundi(BUSH_REFERENCE_MAP / sqrt(maxf(params.bush_count, 1) / MEADOW_BUSH_SHARE))
	)


static func _cell_bushes(
	placing: OverworldPlacer.Placing, oak_buckets: Dictionary[Vector2i, Array], area: Rect2i
) -> Array[OverworldPlacer.Candidate]:
	var size := cell_size(placing.params)
	var found: Array[OverworldPlacer.Candidate] = []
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
	placing: OverworldPlacer.Placing,
	oaks: Array[OverworldPlacer.Candidate],
	oak_buckets: Dictionary[Vector2i, Array],
	area: Rect2i
) -> Array[OverworldPlacer.Candidate]:
	var found: Array[OverworldPlacer.Candidate] = []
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
	placing: OverworldPlacer.Placing,
	oak_buckets: Dictionary[Vector2i, Array],
	spots: PackedVector2Array,
	area: Rect2i,
	found: Array[OverworldPlacer.Candidate]
) -> void:
	var bushes := OverworldPlacer.available(placing, PlaygroundParams.BUSHES)
	for flat in spots:
		var spot := Vector3i(roundi(flat.x), placing.params.ground_y, roundi(flat.y))
		var asset := OverworldPlacer.pick(placing, bushes, spot)
		var rank := WorldHash.hash_int(placing.params.world_seed, spot.x, spot.z, SALT_RANK)
		var bush := OverworldPlacer.Candidate.new(asset, spot, placing.footprints[asset], rank)
		if (
			OverworldPlacer.is_valid(placing, asset, spot)
			and not _touches_any(bush, oak_buckets, placing.reach)
		):
			if area.has_point(Vector2i(spot.x, spot.z)):
				found.append(bush)
			return


static func _touches_any(
	candidate: OverworldPlacer.Candidate, buckets: Dictionary[Vector2i, Array], reach: int
) -> bool:
	for other: OverworldPlacer.Candidate in OverworldPlacer.nearby(candidate.spot, buckets, reach):
		if other.overlaps(candidate):
			return true
	return false
