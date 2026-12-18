extends GutTest
## Pins the overworld's ground mist: height fog that hides the map edge, volumetric mist low over
## the meadow and denser over the river, without washing out ref3's saturated colours.

const LIGHTING := preload("res://demo/scenes/overworld/overworld_lighting.tscn")

var lighting: Node3D
var environment: Environment


func before_each() -> void:
	lighting = LIGHTING.instantiate()
	add_child_autofree(lighting)
	environment = (lighting.get_node("WorldEnvironment") as WorldEnvironment).environment


func test_height_fog_hides_the_edge_and_the_background_matches_it() -> void:
	assert_true(environment.fog_enabled)
	assert_gt(environment.fog_height_density, 0.0)
	assert_lt(environment.fog_density, 0.01, "a thin veil, not a grey picture")
	var fog := environment.fog_light_color
	var background := environment.background_color
	assert_almost_eq(
		Vector3(fog.r, fog.g, fog.b),
		Vector3(background.r, background.g, background.b),
		Vector3.ONE * 0.08
	)


func test_mist_lies_low_over_meadow_and_river() -> void:
	assert_true(environment.volumetric_fog_enabled)
	var meadow := lighting.get_node("GroundMist") as FogVolume
	var river := lighting.get_node("RiverMist") as FogVolume
	assert_lt(meadow.size.y, 4.0, "mist hugs the ground")
	assert_gt((river.material as FogMaterial).density, (meadow.material as FogMaterial).density)


func test_colours_stay_saturated() -> void:
	assert_gt(environment.adjustment_saturation, 1.0)


func test_daylight_transitions_to_twilight_and_moonlight() -> void:
	var sun := lighting.get_node("Sun") as DirectionalLight3D
	var day_colour := environment.background_color
	var day_ambient := environment.ambient_light_energy
	var day_energy := sun.light_energy
	lighting.set("time_of_day", 18.0)
	assert_gt(environment.background_color.r, environment.background_color.b)
	assert_lt(sun.light_energy, day_energy)
	lighting.set("time_of_day", 0.0)
	var moon := lighting.get_node_or_null("Moon") as DirectionalLight3D
	assert_not_null(moon)
	if moon != null:
		assert_gt(moon.light_energy, 0.0)
	assert_almost_eq(sun.light_energy, 0.0, 0.001)
	assert_lt(environment.ambient_light_energy, day_ambient)
	assert_lt(environment.background_color.get_luminance(), day_colour.get_luminance())


func test_clock_wraps_at_midnight_without_a_light_jump() -> void:
	var sun := lighting.get_node("Sun") as DirectionalLight3D
	lighting.set("time_of_day", 23.99)
	var before := sun.basis.z
	lighting.set("cycle_duration_seconds", 240.0)
	assert_true(lighting.has_method("_process"))
	if not lighting.has_method("_process"):
		return
	lighting.call("_process", 0.2)
	assert_almost_eq(lighting.get("time_of_day"), 0.01, 0.0001)
	assert_lt(before.distance_to(sun.basis.z), 0.01)


## The camera sees up to ~38 m past its target; only dense mist at the map edge hides it
## without fogging the middle of the picture. Reaching a little in, it swallows the last trees.
func test_mist_walls_stand_outside_the_map_on_every_side() -> void:
	var map := AABB(Vector3(0, 0, 0), Vector3(100, 10, 100))
	var sides := 0
	for wall: FogVolume in lighting.find_children("EdgeMist*", "FogVolume", false, false):
		var box := AABB(wall.position - wall.size / 2.0, wall.size)
		assert_false(map.has_point(wall.position), "%s stands outside the map" % wall.name)
		assert_true(box.intersects(map), "%s swallows the outermost trees" % wall.name)
		assert_false(box.grow(-6.5).intersects(map), "%s reaches at most 6 m in" % wall.name)
		assert_gt((wall.material as FogMaterial).density, 0.3, wall.name)
		sides += 1
	assert_eq(sides, 4)


## Mist only shows on geometry, never on the plain background colour; a ground plane beyond
## the map gives the edge mist something to fog.
func test_ground_reaches_into_the_edge_mist() -> void:
	var ground := lighting.get_node("EdgeGround") as MeshInstance3D
	var plane := ground.mesh as PlaneMesh
	assert_gt(plane.size.x, 160.0)
	assert_lt(ground.position.y, 2.0, "below the meadow top at 2 m")
	assert_gte(environment.volumetric_fog_length, 110.0, "the mist reaches the walls")


func test_edge_ground_clears_the_puddle_surface() -> void:
	var ground := lighting.get_node("EdgeGround") as MeshInstance3D
	var params := OverworldParams.new()
	var surface := (params.ground_y - OverworldTerrain.TRAIL_DEPTH - 1) * params.voxel_size
	assert_lte(ground.position.y, surface - params.voxel_size, "ground under the puddle voxels")


func test_fit_to_map_keeps_100m_layout() -> void:
	assert_true(lighting.has_method("fit_to_map"))
	if not lighting.has_method("fit_to_map"):
		return
	lighting.call("fit_to_map", 1000.0, 0.3)
	lighting.call("fit_to_map", 100.0)
	var meadow := lighting.get_node("GroundMist") as FogVolume
	assert_eq(meadow.position, Vector3(50, 2.4, 50))
	assert_eq(meadow.size, Vector3(110, 1.6, 110))
	var river := lighting.get_node("RiverMist") as FogVolume
	assert_eq(river.position, Vector3(22, 2.4, 50))
	assert_eq(river.size, Vector3(16, 1.8, 104))
	var right := lighting.get_node("EdgeMistRight") as FogVolume
	assert_eq(right.position, Vector3(112, 5, 50))
	assert_eq(right.size, Vector3(32, 14, 96))


func test_fit_to_map_scales_edges() -> void:
	assert_true(lighting.has_method("fit_to_map"))
	if not lighting.has_method("fit_to_map"):
		return
	lighting.call("fit_to_map", 1000.0, 0.3)
	var river := lighting.get_node("RiverMist") as FogVolume
	assert_eq(river.position, Vector3(300, 2.4, 500))
	assert_eq(river.size, Vector3(16, 1.8, 1004))
	var front := lighting.get_node("EdgeMistFront") as FogVolume
	assert_eq(front.position, Vector3(500, 5, 1012))
	assert_eq(front.size, Vector3(1060, 14, 32))
	var right := lighting.get_node("EdgeMistRight") as FogVolume
	assert_eq(right.position, Vector3(1012, 5, 500))
	assert_eq(right.size, Vector3(32, 14, 996))
	var ground := lighting.get_node("EdgeGround") as MeshInstance3D
	assert_eq(ground.position, Vector3(500, 1.8, 500))
	assert_eq((ground.mesh as PlaneMesh).size, Vector2(1300, 1300))


func test_weather_fog_dims_sun() -> void:
	var sun := lighting.get_node("Sun") as DirectionalLight3D
	var mist := (lighting.get_node("GroundMist") as FogVolume).material as FogMaterial
	var base_energy := sun.light_energy
	var base_fog := environment.fog_density
	var base_mist := mist.density
	assert_true(lighting.has_method("set_weather_fog"))
	if not lighting.has_method("set_weather_fog"):
		return
	lighting.call("set_weather_fog", 0.6, 0.5)
	assert_lt(sun.light_energy, base_energy)
	assert_gt(environment.fog_density, base_fog)
	assert_gt(mist.density, base_mist)
	lighting.call("set_weather_fog", 0.0, 0.0)
	assert_almost_eq(sun.light_energy, base_energy, 0.0001)
	assert_almost_eq(environment.fog_density, base_fog, 0.0001)
	assert_almost_eq(mist.density, base_mist, 0.0001)


func test_flash_returns_to_base() -> void:
	var base := environment.ambient_light_energy
	assert_true(lighting.has_method("flash"))
	if not lighting.has_method("flash"):
		return
	lighting.set("cycle_duration_seconds", 1000000.0)
	lighting.call("flash", 0.6)
	assert_gt(environment.ambient_light_energy, base)
	lighting.call("_process", 0.15)
	assert_almost_eq(environment.ambient_light_energy, base, 0.0001)


func test_wind_strength_zero_stops_sway() -> void:
	var shader := load("res://addons/voxel_playground/voxel/shaders/voxel.gdshader") as Shader
	assert_string_contains(shader.code, "wind_sway * wind_strength")
