extends GutTest
## Pins the overworld's ground mist: height fog that hides the map edge, volumetric mist low over
## the meadow and denser over the river, without washing out ref3's saturated colours.

const LIGHTING := preload("res://scenes/overworld/overworld_lighting.tscn")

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
