extends GutTest
## The cabin is the centre piece of the ref1 world; these checks pin its size and the parts
## that make it read as a log cabin from far away.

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


func _count(material_name: StringName) -> int:
	return counts.get(palette.id_of(material_name), 0)


func test_size() -> void:
	var size := cabin.grid.bounds().size
	assert_between(size.x, 70.0, 90.0)
	assert_between(size.z, 55.0, 75.0)
	assert_between(size.y, 60.0, 100.0)


func test_stands_on_the_ground_around_the_pivot() -> void:
	var bounds := cabin.grid.bounds()
	assert_eq(cabin.pivot, Vector3i.ZERO)
	assert_eq(bounds.position.y, 0.0)
	assert_true(bounds.position.x < 0 and bounds.end.x > 0)
	assert_true(bounds.position.z < 0 and bounds.end.z > 0)


func test_log_cabin_materials_present() -> void:
	for material_name in [
		&"log", &"log_dark", &"log_end", &"roof_shingle", &"roof_shingle_dark", &"moss"
	]:
		assert_gt(_count(material_name), 50, str(material_name))


func test_door_is_recessed_in_the_front_wall() -> void:
	var door := Vector3i(CabinRecipe.DOOR_CENTER, 10, CabinRecipe.HALF.y - 1)
	assert_eq(cabin.grid.get_voxel(door), 0, "recess stays open")
	assert_eq(cabin.grid.get_voxel(door - Vector3i(0, 0, 2)), palette.id_of(&"wood_door"))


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
			assert_true(
				material_name in [&"roof_shingle", &"roof_shingle_dark", &"moss", &"moss_light"],
				"%d,%d: %s" % [x, z, material_name]
			)


## The top log's ends once poked through the roof overhang.
func test_nothing_but_roof_above_the_eave_outside_the_walls() -> void:
	var allowed := [&"roof_shingle", &"roof_shingle_dark", &"moss", &"moss_light"]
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
