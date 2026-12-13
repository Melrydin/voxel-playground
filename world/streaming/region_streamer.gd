@tool
class_name RegionStreamer
extends RefCounted
## Which square regions of the map should exist around a focus point, in metres. A region
## loads when its square touches the view circle and unloads only one region width beyond it,
## so a camera resting on the rim does not load and drop the same region every frame.

var region_metres: float
var regions_per_side: int


func _init(region_size_metres: float, map_metres: float) -> void:
	region_metres = region_size_metres
	regions_per_side = ceili(map_metres / region_size_metres)


## Regions whose square intersects the circle, clipped to the map, nearest centre first.
func wanted(focus: Vector2, radius: float) -> Array[Vector2i]:
	var low := _clamped_region(focus - Vector2.ONE * radius)
	var high := _clamped_region(focus + Vector2.ONE * radius)
	var found: Array[Vector2i] = []
	for z in range(low.y, high.y + 1):
		for x in range(low.x, high.x + 1):
			if distance_to(Vector2i(x, z), focus) <= radius:
				found.append(Vector2i(x, z))
	found.sort_custom(
		func(a: Vector2i, b: Vector2i) -> bool:
			return _centre_distance(a, focus) < _centre_distance(b, focus)
	)
	return found


func covering(area: Rect2) -> Array[Vector2i]:
	var found: Array[Vector2i] = []
	var map_side := regions_per_side * region_metres
	var clipped := area.intersection(Rect2(0, 0, map_side, map_side))
	if not clipped.has_area():
		return found
	var low := _clamped_region(clipped.position)
	var high := _clamped_region(clipped.end)
	for z in range(low.y, high.y + 1):
		for x in range(low.x, high.x + 1):
			found.append(Vector2i(x, z))
	found.sort_custom(
		func(a: Vector2i, b: Vector2i) -> bool:
			return _centre_distance(a, area.get_center()) < _centre_distance(b, area.get_center())
	)
	return found


func to_unload(loaded: Array[Vector2i], focus: Vector2, radius: float) -> Array[Vector2i]:
	return loaded.filter(
		func(region: Vector2i) -> bool: return distance_to(region, focus) > radius + region_metres
	)


## From focus to the nearest point of the region's square; 0 inside it.
func distance_to(region: Vector2i, focus: Vector2) -> float:
	var low := Vector2(region) * region_metres
	return focus.distance_to(focus.clamp(low, low + Vector2.ONE * region_metres))


func _centre_distance(region: Vector2i, focus: Vector2) -> float:
	return ((Vector2(region) + Vector2(0.5, 0.5)) * region_metres).distance_squared_to(focus)


func _clamped_region(point: Vector2) -> Vector2i:
	var region := Vector2i((point / region_metres).floor())
	return region.clamp(Vector2i.ZERO, Vector2i.ONE * (regions_per_side - 1))
