@tool
class_name TreeBuilder
## Places and builds deciduous trees, pines and bushes. Pines gather at the back and the
## sides like ref1_insel.png; deciduous trees spread out; bushes keep close to them.

const SPACING: Dictionary[StringName, int] = {&"deciduous": 90, &"pine": 45, &"bush": 25}
# Horizontal reach of the built shape at scale 1, not of the trunk: deciduous crown blobs
# sit up to ±30 off the trunk in x and z (42.5 diagonal) with radius up to 45; bush blobs
# up to ±10 (14.2) with radius 20; pine tiers have radius 40.
const RADIUS: Dictionary[StringName, float] = {&"deciduous": 88.0, &"pine": 42.0, &"bush": 35.0}
const MAX_ATTEMPTS := 200


class Placement:
	var params: DioramaParams
	var keepout: Array[Rect2i]
	var rng := RandomNumberGenerator.new()
	var trees: Array[Dictionary] = []


static func footprint_radius(type: StringName) -> float:
	return RADIUS[type]


static func place(params: DioramaParams, keepout: Array[Rect2i]) -> Array[Dictionary]:
	var placement := Placement.new()
	placement.params = params
	placement.keepout = keepout
	placement.rng.seed = params.world_seed * 104729 + 3
	_place_kind(placement, &"pine", params.pine_count)
	_place_kind(placement, &"deciduous", params.deciduous_count)
	_place_kind(placement, &"bush", params.bush_count)
	return placement.trees


static func build(
	grid: VoxelGrid, palette: VoxelPalette, trees: Array[Dictionary], noise_seed: int
) -> void:
	var shapes := TreeShapes.new(grid, palette, noise_seed)
	for tree in trees:
		match tree.type:
			&"deciduous":
				shapes.build_deciduous(tree.pos, tree.scale)
			&"pine":
				shapes.build_pine(tree.pos, tree.scale)
			&"bush":
				shapes.build_bush(tree.pos, tree.scale)


static func _place_kind(placement: Placement, type: StringName, count: int) -> void:
	var placed := 0
	for attempt in count * MAX_ATTEMPTS:
		if placed == count:
			return
		var scale := placement.rng.randf_range(0.8, 1.3)
		var spot := _candidate(placement, type, scale).round()
		if _fits(placement, type, spot, scale):
			var position := Vector3i(roundi(spot.x), placement.params.ground_y, roundi(spot.y))
			placement.trees.append({"type": type, "pos": position, "scale": scale})
			placed += 1
	if placed < count:
		push_warning("TreeBuilder placed only %d of %d %s" % [placed, count, type])


static func _candidate(placement: Placement, type: StringName, scale: float) -> Vector2:
	var size := float(placement.params.island_size)
	var rng := placement.rng
	if type == &"pine":
		if rng.randf() < 0.6:
			return Vector2(rng.randf() * size, rng.randf() * size / 3.0)
		var side := rng.randf() * size * 0.15
		return Vector2(side if rng.randf() < 0.5 else size - side, rng.randf() * size)
	if type == &"bush" and not placement.trees.is_empty() and rng.randf() < 0.6:
		var host: Dictionary = placement.trees[rng.randi_range(0, placement.trees.size() - 1)]
		var offset := Vector2.from_angle(rng.randf() * TAU) * rng.randf_range(50.0, 90.0) * scale
		return Vector2(host.pos.x, host.pos.z) + offset
	return Vector2(rng.randf() * size, rng.randf() * size)


static func _fits(placement: Placement, type: StringName, spot: Vector2, scale: float) -> bool:
	var reach := RADIUS[type] * scale
	var size := float(placement.params.island_size)
	if (
		spot.x < ceilf(reach)
		or spot.y < ceilf(reach)
		or spot.x >= size - ceilf(reach)
		or spot.y >= size - ceilf(reach)
	):
		return false
	for rect in placement.keepout:
		if _distance_to_rect(spot, rect) <= reach:
			return false
	for other in placement.trees:
		var spacing := (
			float(SPACING[type])
			if type == &"bush"
			else float(maxi(SPACING[type], SPACING[other.type]))
		)
		if spot.distance_to(Vector2(other.pos.x, other.pos.z)) < spacing:
			return false
	return true


static func _distance_to_rect(point: Vector2, rect: Rect2i) -> float:
	var nearest := point.clamp(Vector2(rect.position), Vector2(rect.end))
	return point.distance_to(nearest)
