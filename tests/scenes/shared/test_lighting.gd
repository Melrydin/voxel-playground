extends GutTest
## Pins the summer light, so a later tweak does not slide back to the flat, neutral ref1 light.


func test_sun_is_low_and_warm() -> void:
	var lighting := (load("res://scenes/shared/lighting.tscn") as PackedScene).instantiate()
	add_child_autofree(lighting)
	var sun := lighting.get_node("Sun") as DirectionalLight3D
	assert_between(sun.rotation_degrees.x, -42.0, -28.0)
	assert_gt(sun.light_color.r - sun.light_color.b, 0.1, "warm")
	var environment := (lighting.get_node("WorldEnvironment") as WorldEnvironment).environment
	assert_gt(environment.adjustment_saturation, 1.0)
	assert_lt(environment.ssao_radius, 1.0)


## Four splits draw every pine up to five times a frame; two keep the soft shadow for less.
func test_sun_uses_two_shadow_splits() -> void:
	var lighting := (load("res://scenes/shared/lighting.tscn") as PackedScene).instantiate()
	add_child_autofree(lighting)
	var sun := lighting.get_node("Sun") as DirectionalLight3D
	assert_eq(sun.directional_shadow_mode, DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS)
