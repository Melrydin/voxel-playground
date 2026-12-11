extends GutTest
## The cabin is the centre piece of the ref1 world; these checks pin its size and the parts
## that make it read as a log cabin from far away.

const STONES: Array[StringName] = [&"foundation_stone", &"foundation_stone_dark"]

var palette: VoxelPalette
var cabin: VoxelAsset
var counts: Dictionary


func before_all() -> void:
	palette = DefaultPalette.build()
	cabin = AssetCatalog.build(&"cabin", palette)
	counts = {}
	for key in cabin.grid.chunk_keys():
		var data := cabin.grid.get_chunk(key)
		for id in palette.materials.size() + 1:
			counts[id] = counts.get(id, 0) + data.count(id)


func _in_chimney(x: int, z: int) -> bool:
	var offset := Vector2i(x, z) - CabinRoof.CHIMNEY
	var half := CabinRoof.CHIMNEY_SIZE / 2
	return offset.x >= -half and offset.x < half and offset.y >= -half and offset.y < half


func _top_y(x: int, z: int) -> int:
	for y in range(160, -1, -1):
		if cabin.grid.get_voxel(Vector3i(x, y, z)) != 0:
			return y
	return -1


func _count(material_name: StringName) -> int:
	return counts.get(palette.id_of(material_name), 0)


func test_size() -> void:
	var size := cabin.grid.bounds().size
	assert_between(size.x, 70.0, 90.0)
	assert_between(size.z, 55.0, 75.0)
	assert_between(size.y, 70.0, 130.0)


func test_stands_on_the_ground_around_the_pivot() -> void:
	var bounds := cabin.grid.bounds()
	assert_eq(cabin.pivot, Vector3i.ZERO)
	assert_eq(bounds.position.y, 0.0)
	assert_true(bounds.position.x < 0 and bounds.end.x > 0)
	assert_true(bounds.position.z < 0 and bounds.end.z > 0)


func test_log_cabin_materials_present() -> void:
	for material_name in [
		&"log",
		&"log_dark",
		&"log_end",
		&"roof_shingle",
		&"roof_shingle_dark",
		&"moss",
		&"foundation_stone"
	]:
		assert_gt(_count(material_name), 50, str(material_name))


func test_door_is_recessed_in_the_front_wall() -> void:
	var door := Vector3i(
		CabinRecipe.DOOR_CENTER, CabinRecipe.FOUNDATION + 10, CabinRecipe.HALF.y - 1
	)
	assert_eq(cabin.grid.get_voxel(door), 0, "recess stays open")
	assert_eq(cabin.grid.get_voxel(door - Vector3i(0, 0, 2)), palette.id_of(&"door_dark"))
	var half_width := CabinRecipe.DOOR_SIZE.x / 2
	for side_x in [door.x - half_width - 1, door.x + half_width]:
		var post := Vector3i(side_x, door.y, door.z)
		assert_eq(cabin.grid.get_voxel(post), palette.id_of(&"log_end"), "post at x %d" % side_x)


## ref4: the logs rest on a grey stone plinth that shows one voxel in front of the walls.
func test_walls_stand_on_a_stone_foundation() -> void:
	var stones := [palette.id_of(&"foundation_stone"), palette.id_of(&"foundation_stone_dark")]
	var half := CabinRecipe.HALF
	for spot: Vector2i in [
		Vector2i(0, -half.y), Vector2i(0, half.y - 1), Vector2i(-half.x, 0), Vector2i(half.x - 1, 0)
	]:
		for y in CabinRecipe.FOUNDATION:
			assert_has(
				stones, cabin.grid.get_voxel(Vector3i(spot.x, y, spot.y)), "%s y %d" % [spot, y]
			)
	assert_has(stones, cabin.grid.get_voxel(Vector3i(20, 1, half.y)), "plinth sticks out")


func test_stone_stairs_lead_to_the_door() -> void:
	var stones := [palette.id_of(&"foundation_stone"), palette.id_of(&"foundation_stone_dark")]
	var front := CabinRecipe.HALF.y
	assert_has(stones, cabin.grid.get_voxel(Vector3i(CabinRecipe.DOOR_CENTER, 1, front + 2)))
	for y in 11:
		assert_eq(
			cabin.grid.get_voxel(Vector3i(CabinRecipe.DOOR_CENTER, y, front + 9)), 0, "y %d" % y
		)


func test_log_ends_stick_out_at_the_corners() -> void:
	# outside the west wall, level with the back wall: only a log end can be there
	var corner := Vector3i(-CabinRecipe.HALF.x - 2, 10, -CabinRecipe.HALF.y + 1)
	var found := false
	for y in range(0, CabinRecipe.EAVE):
		found = (
			found
			or cabin.grid.get_voxel(Vector3i(corner.x, y, corner.z)) == palette.id_of(&"log_end")
		)
	assert_true(found)


func test_roof_covers_the_walls() -> void:
	for x in range(-CabinRecipe.HALF.x, CabinRecipe.HALF.x, 7):
		for z in range(-CabinRecipe.HALF.y, CabinRecipe.HALF.y, 7):
			var top := 0
			for y in range(120, -1, -1):
				top = cabin.grid.get_voxel(Vector3i(x, y, z))
				if top != 0:
					break
			var material_name := palette.get_def(top).name
			var allowed := CabinRoof.ROOF_MATERIALS if not _in_chimney(x, z) else STONES
			assert_has(allowed, material_name, "%d,%d" % [x, z])


## The top log's ends once poked through the roof overhang.
func test_nothing_but_roof_above_the_eave_outside_the_walls() -> void:
	var allowed := CabinRoof.ROOF_MATERIALS
	var reach := CabinRecipe.HALF + Vector2i.ONE * CabinRecipe.LOG_END
	for x in range(-reach.x, reach.x):
		for z in range(-reach.y, reach.y):
			var within_x := x >= -CabinRecipe.HALF.x and x < CabinRecipe.HALF.x
			if within_x and (z >= -CabinRecipe.HALF.y):
				continue  # walls, and the door step in front
			for y in range(CabinRecipe.EAVE - CabinRecipe.LOG, 120):
				var id := cabin.grid.get_voxel(Vector3i(x, y, z))
				if id != 0:
					assert_true(palette.get_def(id).name in allowed, "%d,%d,%d" % [x, y, z])


## The world starts the footpath at the door; it keeps its own copy of the offset because
## recipes are not a runtime dependency.
func test_world_path_starts_at_the_door() -> void:
	var offset := DioramaGenerator.CABIN_DOOR_OFFSET
	assert_eq(offset.x, CabinRecipe.DOOR_CENTER)
	assert_between(offset.z, CabinRecipe.HALF.y, CabinRecipe.HALF.y + 10)


## ref4's roof slopes down on all four sides; a gable would keep the side walls tall.
func test_roof_is_hipped() -> void:
	var side := Vector3i(-CabinRecipe.HALF.x + 1, 0, 0)
	var top := _top_y(side.x, side.z)
	assert_has(
		CabinRoof.ROOF_MATERIALS,
		palette.get_def(cabin.grid.get_voxel(Vector3i(side.x, top, 0))).name
	)
	assert_lt(top, CabinRoof.peak_height() - 15)


func test_chimney_rises_above_the_peak_and_is_open() -> void:
	var chimney := CabinRoof.CHIMNEY
	var corner := Vector3i(
		chimney.x - CabinRoof.CHIMNEY_SIZE / 2, CabinRoof.peak_height() + 5, chimney.y
	)
	assert_has(STONES, palette.get_def(cabin.grid.get_voxel(corner)).name)
	var top := _top_y(corner.x, corner.z)
	assert_eq(cabin.grid.get_voxel(Vector3i(chimney.x, top, chimney.y)), 0, "the flue is open")


## ref4's slates are loose pieces at different heights, not a smooth ramp.
func test_roof_surface_is_rough() -> void:
	var start := -CabinRecipe.HALF.x - CabinRecipe.OVERHANG
	var drops := 0
	for x in range(start, start + 24):
		if _top_y(x + 1, 0) <= _top_y(x, 0):
			drops += 1
	assert_gt(drops, 0)


## ref4's small things make the cabin read as lived in: a lit lantern by the door, a bench
## under the window, a stack of firewood at the corner.
func test_cabin_has_a_lantern_beside_the_door() -> void:
	assert_gt(_count(&"lantern_glow"), 2)
	var glow := CabinProps.LANTERN_AT + CabinProps.LANTERN_GLOW_OFFSET
	assert_eq(cabin.grid.get_voxel(glow), palette.id_of(&"lantern_glow"))
	for side in [Vector3i.LEFT, Vector3i.RIGHT]:
		assert_eq(cabin.grid.get_voxel(glow + side), palette.id_of(&"window_frame"))


func test_bench_stands_free_of_the_wall() -> void:
	var bench := CabinProps.BENCH_AT
	assert_eq(
		cabin.grid.get_voxel(Vector3i(bench.x, CabinRecipe.FOUNDATION, bench.z)),
		palette.id_of(&"log_end"),
		"leg"
	)
	var seat := bench + Vector3i(CabinProps.BENCH_LENGTH / 2, 0, 0)
	assert_eq(cabin.grid.get_voxel(seat), palette.id_of(&"log_end"), "seat")
	assert_eq(cabin.grid.get_voxel(seat + Vector3i(0, 0, -1)), 0, "gap to the wall")


func test_firewood_is_stacked_at_the_corner() -> void:
	assert_gt(_count(&"firewood"), 40)
	assert_ne(cabin.grid.get_voxel(CabinProps.WOODPILE_AT), 0)
