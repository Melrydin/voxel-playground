extends GutTest
## The director wires the agents into the overworld scene: what it spawns there is what the
## user asked for, twelve sheep in the pen and a man and a woman walking round the cabin.

var director: AgentDirector
var params: OverworldParams


func before_all() -> void:
	var scene := (load("res://scenes/overworld/overworld.tscn") as PackedScene).instantiate()
	params = (scene.get_node("DioramaGenerator") as DioramaGenerator).params
	scene.free()
	var plan := DioramaGenerator.plan_world(params, AssetLibrary.ASSET_FOLDER)
	director = AgentDirector.new()
	add_child(director)
	director.start(plan, params)


func after_all() -> void:
	director.free()


func test_twelve_sheep_in_the_pen() -> void:
	var sheep := director.sheep()
	assert_eq(sheep.size(), 12)
	assert_true(sheep.home.has_area())
	for position in sheep.positions:
		assert_true(sheep.home.has_point(position), str(position))


func test_a_man_and_a_woman() -> void:
	var villagers := director.villagers()
	assert_eq(villagers.size(), 2)
	assert_eq(villagers[0].species, &"villager_man")
	assert_eq(villagers[1].species, &"villager_woman")
	assert_eq(villagers[0].size() + villagers[1].size(), 2)


func test_everyone_moves_and_sheep_stay_home() -> void:
	director.set_focus(Vector2(50, 50))
	var sheep_start := director.sheep().positions.duplicate()
	var man_start := director.villagers()[0].positions[0]
	for frame in 600:
		director.step(1.0 / 30.0)
	var moved := 0
	for index in sheep_start.size():
		if director.sheep().positions[index].distance_to(sheep_start[index]) > 0.2:
			moved += 1
		assert_true(director.sheep().home.has_point(director.sheep().positions[index]))
	assert_gt(moved, 3, "sheep wander")
	assert_gt(director.villagers()[0].positions[0].distance_to(man_start), 2.0, "the man walks")
	assert_gt(director.last_step_ms(), 0.0)


func test_agents_stand_on_the_ground() -> void:
	var ground := director.ground_at(Vector2(60, 50))
	assert_almost_eq(ground, params.ground_y * params.voxel_size, 0.001)
