@tool
class_name AssetPlacer
## Places the voxel assets on the island like ref1: the cabin first, a birch beside it, a
## dense jittered grid of pines wherever the layout says forest, oaks and bushes along the edge.

const PINES: Array[StringName] = [&"pine_1", &"pine_2", &"pine_3", &"pine_4", &"pine_5", &"pine_6"]
const BIRCHES: Array[StringName] = [&"birch_1", &"birch_2"]
const OAKS: Array[StringName] = [&"oak_1", &"oak_2", &"oak_3"]
const BUSHES: Array[StringName] = [&"bush_1", &"bush_2", &"bush_3"]
const BIRCH_BESIDE_CABIN := Vector3i(-62, 0, -26)
const MAX_ATTEMPTS := 200


class Placing:
	var params: DioramaParams
	var layout: WorldLayout
	var footprints: Dictionary[StringName, int]
	var rng := RandomNumberGenerator.new()
	var placed: Array[AssetPlacement] = []


static func place(
	params: DioramaParams, layout: WorldLayout, footprints: Dictionary[StringName, int]
) -> Array[AssetPlacement]:
	var placing := Placing.new()
	placing.params = params
	placing.layout = layout
	placing.footprints = footprints
	placing.rng.seed = params.world_seed * 104729 + 7
	if footprints.has(&"cabin"):
		placing.placed.append(AssetPlacement.new(&"cabin", layout.cabin_position(), 0))
	_place_birches(placing)
	_place_pines(placing)
	_place_oaks(placing)
	_place_bushes(placing)
	return placing.placed


## Widest horizontal reach of any voxel from the pivot; turning by 90° keeps it.
static func footprint_of(asset: VoxelAsset) -> int:
	var footprint := footprint_rect_of(asset)
	return maxi(
		maxi(-footprint.position.x, footprint.end.x), maxi(-footprint.position.y, footprint.end.y)
	)


static func footprint_rect_of(asset: VoxelAsset) -> Rect2i:
	var bounds := asset.bounds()
	var low := Vector3i(bounds.position) - asset.pivot
	var high := Vector3i(bounds.end) - asset.pivot
	return Rect2i(low.x, low.z, high.x - low.x, high.z - low.z)


## Names from `family` that have a footprint, i.e. whose asset file actually loaded.
static func _available(placing: Placing, family: Array[StringName]) -> Array[StringName]:
	return family.filter(func(asset: StringName) -> bool: return placing.footprints.has(asset))


static func _place_birches(placing: Placing) -> void:
	var beside := placing.layout.cabin_position() + BIRCH_BESIDE_CABIN
	var birches := _available(placing, BIRCHES)
	if birches.is_empty():
		return
	for index in placing.params.birch_count:
		var asset := birches[index % birches.size()]
		if index == 0:
			_add(placing, asset, beside)
		else:
			_place_randomly(
				placing,
				asset,
				func(strength: float) -> bool: return strength > 0.3 and strength < 0.6
			)


static func _place_pines(placing: Placing) -> void:
	var pines := _available(placing, PINES)
	if pines.is_empty():
		return
	var spacing := placing.params.pine_spacing
	for z in range(spacing / 2, placing.params.island_size, spacing):
		for x in range(spacing / 2, placing.params.island_size, spacing):
			var jitter := Vector2i(
				placing.rng.randi_range(-spacing / 3, spacing / 3),
				placing.rng.randi_range(-spacing / 3, spacing / 3)
			)
			var spot := Vector3i(x + jitter.x, placing.params.ground_y, z + jitter.y)
			var asset := pines[placing.rng.randi_range(0, pines.size() - 1)]
			if (
				placing.layout.forest_strength(spot.x, spot.z) >= 0.5
				and _fits(placing, asset, spot)
			):
				_add(placing, asset, spot)


## Round oaks where forest and meadow meet, a little further into the meadow than birches.
static func _place_oaks(placing: Placing) -> void:
	var oaks := _available(placing, OAKS)
	if oaks.is_empty():
		return
	for index in placing.params.oak_count:
		var asset := oaks[placing.rng.randi_range(0, oaks.size() - 1)]
		_place_randomly(
			placing,
			asset,
			func(strength: float) -> bool: return strength >= 0.2 and strength <= 0.5
		)


static func _place_bushes(placing: Placing) -> void:
	var bushes := _available(placing, BUSHES)
	if bushes.is_empty():
		return
	for index in placing.params.bush_count:
		var asset := bushes[placing.rng.randi_range(0, bushes.size() - 1)]
		var on_meadow := placing.rng.randf() < 0.3
		var wanted := func(strength: float) -> bool:
			return strength < 0.1 if on_meadow else (strength > 0.15 and strength < 0.5)
		_place_randomly(placing, asset, wanted)


static func _place_randomly(placing: Placing, asset: StringName, wanted: Callable) -> void:
	for attempt in MAX_ATTEMPTS:
		var size := placing.params.island_size
		var spot := Vector3i(
			placing.rng.randi_range(0, size - 1),
			placing.params.ground_y,
			placing.rng.randi_range(0, size - 1)
		)
		if (
			wanted.call(placing.layout.forest_strength(spot.x, spot.z))
			and _fits(placing, asset, spot)
		):
			_add(placing, asset, spot)
			return
	Log.warn("no spot found for %s" % asset, "Placer")


static func _fits(placing: Placing, asset: StringName, spot: Vector3i) -> bool:
	var reach := placing.footprints.get(asset, 0) as int
	var size := placing.params.island_size
	if spot.x < reach or spot.z < reach or spot.x > size - reach or spot.z > size - reach:
		return false
	var cabin := placing.layout.cabin_position()
	var distance := Vector2(spot.x - cabin.x, spot.z - cabin.z).length()
	var keep_out := placing.footprints.get(&"cabin", 0) as int + reach
	if not String(asset).begins_with("birch") and not String(asset).begins_with("bush"):
		keep_out = placing.layout.clearing_radius() + reach
	return distance >= keep_out


static func _add(placing: Placing, asset: StringName, spot: Vector3i) -> void:
	placing.placed.append(AssetPlacement.new(asset, spot, placing.rng.randi_range(0, 3)))
