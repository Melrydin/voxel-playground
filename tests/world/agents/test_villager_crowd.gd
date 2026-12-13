extends GutTest
## The crowd picks each villager's clip and writes it into the instance data the villager
## shader reads; a wrong clip or a reallocated buffer shows at once in town.


func _baked() -> BakedVillager:
	var baked := BakedVillager.new()
	baked.mesh = BoxMesh.new()
	var image := Image.create(60, 100, false, Image.FORMAT_RGBAF)
	baked.bones = ImageTexture.create_from_image(image)
	baked.clips = {
		"idle": Vector3i(0, 60, 1),
		"walk": Vector3i(60, 30, 1),
		"run": Vector3i(90, 20, 1),
		"wave": Vector3i(0, 1, 1),
		"work": Vector3i(1, 1, 1),
	}
	return baked


func _crowd(herd: Herd, capacity: int = 16) -> VillagerCrowd:
	var crowd := VillagerCrowd.new()
	crowd.capacity = capacity
	add_child_autofree(crowd)
	crowd.bind(herd, _baked(), func(_point: Vector2) -> float: return 0.0)
	return crowd


func test_crowd_picks_clip_by_speed() -> void:
	var herd := Herd.new(&"villager_man")
	for speed in [0.0, 1.2, 3.0]:
		var index := herd.add(Vector2(1, 1), 0.0)
		herd.speeds[index] = speed
	var working := herd.add(Vector2(2, 2), 0.0)
	herd.actions[working] = VillagerCrowd.ACTION_WORK
	var crowd := _crowd(herd)
	crowd.sync()
	var buffer := crowd.buffer()
	var first_rows: Array[float] = []
	for index in 4:
		first_rows.append(buffer[index * HerdView.STRIDE + 12])
	assert_eq(first_rows, [0.0, 60.0, 90.0, 1.0])
	assert_eq(buffer[1 * HerdView.STRIDE + 13], 30.0, "walk frame count")


func test_crowd_never_reallocates() -> void:
	var herd := Herd.new(&"villager_woman")
	var crowd := _crowd(herd, 64)
	var multimesh := crowd.multimesh()
	for count in [3, 40, 64]:
		while herd.size() < count:
			herd.add(Vector2(herd.size(), 1), 0.0)
		crowd.sync()
		assert_eq(multimesh.instance_count, 64)
		assert_eq(multimesh.visible_instance_count, count)


func test_offsets_differ_between_villagers() -> void:
	var herd := Herd.new(&"villager_man")
	herd.add(Vector2(1, 1), 0.0)
	herd.add(Vector2(2, 1), 0.0)
	var crowd := _crowd(herd)
	crowd.sync()
	assert_ne(crowd.buffer()[14], crowd.buffer()[HerdView.STRIDE + 14])


func test_crowd_compacts_visible_instances_without_changing_their_animation_offsets() -> void:
	var herd := Herd.new(&"villager_man")
	herd.add(Vector2(1, 1), 0.0)
	herd.add(Vector2(9, 9), 0.0)
	var crowd := _crowd(herd)
	crowd.sync()
	var visible_offset := crowd.buffer()[HerdView.STRIDE + 14]
	crowd.sync(Rect2(8, 8, 2, 2))
	assert_eq(crowd.multimesh().visible_instance_count, 1)
	assert_eq(crowd.buffer()[3], 9.0)
	assert_eq(crowd.buffer()[14], visible_offset)
