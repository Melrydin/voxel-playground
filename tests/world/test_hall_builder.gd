extends GutTest

var palette: VoxelPalette
var params: DioramaParams
var grid: VoxelGrid
var layout: Dictionary
var counts: Dictionary


func before_all() -> void:
	palette = DefaultPalette.build()
	params = DioramaParams.new()
	grid = VoxelGrid.new()
	HallBuilder.build(grid, palette, params)
	layout = HallBuilder.layout(params)
	counts = _count_materials(grid)


func _count_materials(target: VoxelGrid) -> Dictionary:
	var result := {}
	for key in target.chunk_keys():
		var data := target.get_chunk(key)
		for id in palette.materials.size() + 1:
			result[id] = result.get(id, 0) + data.count(id)
	return result


func _count(material_name: StringName) -> int:
	return counts.get(palette.id_of(material_name), 0)


func test_layout_inside_island() -> void:
	var footprint: Rect2i = layout.footprint
	assert_true(Rect2i(0, 0, params.island_size, params.island_size).encloses(footprint))
	assert_between(footprint.size.x, 500, 620)


func test_path_rect_runs_from_door_to_island_edge() -> void:
	var path: Rect2i = layout.path_rect
	var door: Vector3i = layout.door_center
	assert_eq(path.position.y, door.z)
	assert_eq(path.end.y, params.island_size)
	assert_true(path.position.x < door.x and door.x < path.end.x)


func test_chimney_top_height() -> void:
	assert_eq(layout.chimney_top, params.ground_y + 280)
	var origin: Vector3i = layout.origin
	assert_gt(grid.get_voxel(Vector3i(origin.x + 140, layout.chimney_top - 1, origin.z + 50)), 0)
	assert_eq(grid.get_voxel(Vector3i(origin.x + 140, layout.chimney_top + 1, origin.z + 50)), 0)


func test_front_wall_has_brick_variation() -> void:
	var origin: Vector3i = layout.origin
	var seen := {}
	for x in range(10, 120):
		seen[grid.get_voxel(Vector3i(origin.x + x, origin.y + 20, origin.z + 159))] = true
	assert_true(seen.has(palette.id_of(&"brick")), "brick")
	assert_true(seen.has(palette.id_of(&"brick_dark")), "brick_dark")
	assert_true(seen.has(palette.id_of(&"mortar")), "mortar")


func test_hall_materials_present() -> void:
	assert_gt(_count(&"slate"), 1000)
	assert_gt(_count(&"moss"), 100)
	assert_gt(_count(&"window_glow"), 0)
	assert_gt(_count(&"ivy"), 0)
	assert_gt(_count(&"plaster"), 0)
	assert_gt(_count(&"timber"), 0)
	assert_gt(_count(&"firewood"), 0)
	assert_gt(_count(&"lantern_glow"), 0)


func test_gate_is_recessed_door() -> void:
	var door: Vector3i = layout.door_center
	assert_eq(grid.get_voxel(door + Vector3i(3, 30, -3)), palette.id_of(&"wood_door"))
	assert_eq(grid.get_voxel(door + Vector3i(3, 30, -1)), 0, "recess stays open")


func test_lanterns_are_glowing_voxels() -> void:
	assert_eq(layout.lanterns.size(), 2)
	for lantern: Vector3i in layout.lanterns:
		assert_eq(grid.get_voxel(lantern), palette.id_of(&"lantern_glow"))


func test_nothing_below_ground() -> void:
	var origin: Vector3i = layout.origin
	assert_eq(grid.get_voxel(Vector3i(origin.x + 200, origin.y - 1, origin.z + 159)), 0)


func test_moss_density_zero_means_no_moss() -> void:
	var bare := DioramaParams.new()
	bare.moss_density = 0.0
	var bare_grid := VoxelGrid.new()
	HallBuilder.build(bare_grid, palette, bare)
	var moss := palette.id_of(&"moss")
	var moss_light := palette.id_of(&"moss_light")
	for key in bare_grid.chunk_keys():
		var data := bare_grid.get_chunk(key)
		assert_false(data.has(moss) or data.has(moss_light), str(key))
