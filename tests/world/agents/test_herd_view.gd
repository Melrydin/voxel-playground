extends GutTest
## A MultiMesh reallocates its buffer when instance_count changes; the herd must grow and
## shrink through visible_instance_count only.


func _view(capacity: int) -> HerdView:
	var view := HerdView.new()
	view.capacity = capacity
	add_child_autofree(view)
	return view


func _flat(_point: Vector2) -> float:
	return 2.0


func test_sync_never_reallocates() -> void:
	var herd := Herd.new(&"sheep")
	var view := _view(1000)
	view.bind(herd, BoxMesh.new(), BoxMesh.new(), _flat)
	var near := view.near_multimesh()
	for count in [10, 300, 900]:
		while herd.size() < count:
			herd.add(Vector2(herd.size() * 0.1, 5), 0.0)
		view.sync()
		assert_eq(near.instance_count, 1000)
		assert_eq(near.visible_instance_count, count)
	assert_same(view.near_multimesh(), near)


func test_sync_writes_phase_into_custom_data() -> void:
	var herd := Herd.new(&"sheep")
	herd.add(Vector2(3, 4), PI / 2.0)
	herd.phases[0] = 2.25
	herd.speeds[0] = 0.5
	var view := _view(8)
	view.bind(herd, BoxMesh.new(), BoxMesh.new(), _flat)
	view.sync()
	var buffer := view.near_buffer()
	assert_almost_eq(buffer[12], 0.25, 0.0001, "phase fraction")
	assert_almost_eq(buffer[13], 0.5, 0.0001, "speed")
	# Rows of the 3 × 4 transform: the origin is the last column.
	var placed := Transform3D(
		Vector3(buffer[0], buffer[4], buffer[8]),
		Vector3(buffer[1], buffer[5], buffer[9]),
		Vector3(buffer[2], buffer[6], buffer[10]),
		Vector3(buffer[3], buffer[7], buffer[11])
	)
	assert_almost_eq(placed.origin, Vector3(3, 2, 4), Vector3.ONE * 0.0001)
	assert_almost_eq(
		placed.basis * Vector3.BACK, Vector3(1, 0, 0), Vector3.ONE * 0.0001, "heading 90° faces +x"
	)
	assert_eq(placed.basis, Basis(Vector3.UP, PI / 2.0), "same turn as the generator's instances")


func test_far_agents_use_the_lod_copy() -> void:
	var herd := Herd.new(&"sheep")
	herd.add(Vector2(1, 1), 0.0)
	herd.add(Vector2(2, 2), 0.0)
	herd.tiers[1] = AgentTiers.FAR
	var view := _view(8)
	view.bind(herd, BoxMesh.new(), BoxMesh.new(), _flat)
	view.sync()
	assert_eq(view.near_multimesh().visible_instance_count, 1)
	assert_eq(view.far_multimesh().visible_instance_count, 1)
	view.sync(Rect2(10, 10, 1, 1))
	assert_eq(view.near_multimesh().visible_instance_count, 0)
	assert_eq(view.far_multimesh().visible_instance_count, 0)


## The creature shader seeds each sheep's cube brightness from this value; seeding from the
## position re-rolled every cube every 5 cm, so walking wool flickered.
func test_brightness_seed_is_stable_per_agent() -> void:
	var herd := Herd.new(&"sheep")
	herd.add(Vector2(1, 1), 0.0)
	herd.add(Vector2(2, 2), 0.0)
	var view := _view(8)
	view.bind(herd, BoxMesh.new(), BoxMesh.new(), _flat)
	view.sync()
	var seed := view.near_buffer()[14]
	herd.positions[0] = Vector2(1.37, 1.21)
	view.sync()
	assert_eq(view.near_buffer()[14], seed, "same seed after a step")
	assert_ne(view.near_buffer()[AgentLayer.STRIDE + 14], seed, "another sheep, another seed")
