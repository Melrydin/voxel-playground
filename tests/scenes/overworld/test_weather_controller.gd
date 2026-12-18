extends GutTest

const PRECIPITATION := "res://demo/scenes/overworld/precipitation.tscn"


func _controller(seed: int = 1, interval: float = 0.0) -> Node3D:
	assert_true(ResourceLoader.exists(PRECIPITATION), "the precipitation scene is available")
	if not ResourceLoader.exists(PRECIPITATION):
		return null
	var scene := (load(PRECIPITATION) as PackedScene).instantiate() as Node3D
	scene.set("world_seed", seed)
	scene.set("auto_change_seconds", interval)
	add_child_autofree(scene)
	scene.set_process(false)
	return scene


func test_set_weather_instant_applies_values() -> void:
	var weather := _controller()
	if weather == null:
		return
	var rain := weather.get_node("Rain") as GPUParticles3D
	var snow := weather.get_node("Snow") as GPUParticles3D
	assert_false(rain.emitting)
	weather.call("set_weather", &"storm", 0.0)
	assert_eq(rain.amount_ratio, 1.0)
	assert_true(rain.emitting)
	assert_false(snow.emitting)
	assert_true((weather.get_node("HeightField") as Node3D).visible)
	weather.call("set_weather", &"snow", 0.0)
	assert_false(rain.emitting)
	assert_true(snow.emitting)
	assert_almost_eq(snow.amount_ratio, 0.85, 0.001)
	weather.call("set_weather", &"clear", 0.0)
	assert_false(snow.emitting)


func test_box_follows_focus() -> void:
	var weather := _controller()
	if weather == null:
		return
	var rain := weather.get_node("Rain") as GPUParticles3D
	var snow := weather.get_node("Snow") as GPUParticles3D
	var field := weather.get_node("HeightField") as GPUParticlesCollisionHeightField3D
	var resting := field.global_position
	weather.call("follow", Vector3(150, 2, 170))
	assert_eq(field.global_position, resting)
	weather.call("set_weather", &"rain", 0.0)
	for focus: Vector3 in [Vector3(22, 2, 45), Vector3(700, 2, 450)]:
		weather.call("follow", focus)
		assert_eq(rain.global_position, focus + Vector3.UP * 25)
		assert_eq(snow.global_position, rain.global_position)
		assert_almost_eq(
			Vector2(field.global_position.x, field.global_position.z),
			Vector2(focus.x, focus.z),
			Vector2.ONE
		)
	assert_false(rain.local_coords)
	assert_false(snow.local_coords)
	var material := rain.process_material as ParticleProcessMaterial
	assert_eq(material.collision_mode, ParticleProcessMaterial.COLLISION_HIDE_ON_CONTACT)


func test_auto_change_is_deterministic_for_seed() -> void:
	var first := _controller(17, 3.0)
	var second := _controller(17, 3.0)
	if first == null or second == null:
		return
	var states: Dictionary = {}
	for index in 12:
		first.call("advance_weather", 3.0)
		second.call("advance_weather", 1.0)
		second.call("advance_weather", 2.0)
		assert_eq(first.get("weather_name"), second.get("weather_name"))
		states[first.get("weather_name")] = true
	assert_gt(states.size(), 1)


func test_weather_snow_combines_with_the_season() -> void:
	var weather := _controller()
	if weather == null:
		return
	var clock := SeasonClock.new()
	add_child_autofree(clock)
	weather.set("season_clock", clock)
	clock.set_season(3.1)
	var seasonal_cover := clock.snow_cover()
	weather.call("set_weather", &"snow", 0.0)
	assert_gte(clock.snow_cover(), seasonal_cover)
	clock.set_season(1.0)
	assert_gt(clock.snow_cover(), 0.0)
	weather.call("set_weather", &"clear", 0.0)
	assert_eq(clock.snow_cover(), 0.0)
	clock.set_season(3.1)
	assert_eq(clock.snow_cover(), seasonal_cover)


func test_precipitation_uses_the_scene_particle_capacities() -> void:
	var weather := _controller()
	if weather == null:
		return
	var rain := weather.get_node("Rain") as GPUParticles3D
	var snow := weather.get_node("Snow") as GPUParticles3D
	assert_eq(rain.amount, 6000)
	assert_eq(snow.amount, 4000)


func test_clear_weather_leaves_both_emitters_and_height_field_inactive() -> void:
	var weather := _controller()
	if weather == null:
		return
	weather.call("set_weather", &"storm", 0.0)
	weather.call("set_weather", &"clear", 0.0)
	for path: String in ["Rain", "Snow", "HeightField"]:
		assert_false((weather.get_node(path) as Node3D).visible, path)
	assert_false((weather.get_node("Rain") as GPUParticles3D).emitting)
	assert_false((weather.get_node("Snow") as GPUParticles3D).emitting)
