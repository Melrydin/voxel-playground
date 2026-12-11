@tool
class_name HallBuilder
## Places the factory hall recipe on the island and describes its layout (path, lanterns).
## Temporary: the ref1 world replaces it with placed voxel assets.


static func layout(params: DioramaParams) -> Dictionary:
	var origin := _origin(params)
	var door := origin + Vector3i(HallRecipe.GATE_CENTER, 0, HallRecipe.MAIN.y)
	var path_width := HallRecipe.GATE_SIZE.x + 20
	var path := Rect2i(door.x - path_width / 2, door.z, path_width, params.island_size - door.z)
	var lanterns: Array[Vector3i] = []
	var gate_half := HallRecipe.GATE_SIZE.x / 2
	for along in [HallRecipe.GATE_CENTER - gate_half - 12, HallRecipe.GATE_CENTER + gate_half + 12]:
		lanterns.append(
			origin + HallRecipe.main_front().at(along, -3, HallDetails.LANTERN_HEIGHT + 1)
		)
	var footprint_size := HallRecipe.FOOTPRINT_SIZE
	return {
		"origin": origin,
		"footprint":
		Rect2i(
			origin.x + HallRecipe.FOOTPRINT_LEFT, origin.z - 8, footprint_size.x, footprint_size.y
		),
		"door_center": door,
		"path_rect": path,
		"lanterns": lanterns,
		"chimney_top": params.ground_y + HallRecipe.CHIMNEY_HEIGHT,
	}


static func build(grid: VoxelGrid, palette: VoxelPalette, params: DioramaParams) -> void:
	HallRecipe.build(
		grid, palette, _origin(params), params.world_seed, params.moss_density, params.ivy_density
	)


static func _origin(params: DioramaParams) -> Vector3i:
	var size := HallRecipe.FOOTPRINT_SIZE
	var x := (params.island_size - size.x) / 2 - HallRecipe.FOOTPRINT_LEFT
	var z := roundi(params.island_size * 0.4) - size.y / 2 + 8
	return Vector3i(x, params.ground_y, z)
