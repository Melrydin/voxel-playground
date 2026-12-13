extends GutTest
## Tiers decide how often an agent is simulated; a wrong tier either wastes the frame or
## freezes sheep right in front of the camera.


func test_assign_by_distance_to_focus() -> void:
	var herd := Herd.new(&"sheep")
	herd.add(Vector2(1, 0), 0.0)
	herd.add(Vector2(30, 0), 0.0)
	herd.add(Vector2(90, 0), 0.0)
	AgentTiers.assign(herd, Vector2.ZERO, 25.0, 60.0)
	assert_eq(Array(herd.tiers), [AgentTiers.NEAR, AgentTiers.MID, AgentTiers.FAR])


func test_due_by_tier() -> void:
	assert_true(AgentTiers.due(AgentTiers.NEAR, 7, 3))
	assert_true(AgentTiers.due(AgentTiers.MID, 12, 3))
	assert_false(AgentTiers.due(AgentTiers.MID, 13, 3))
	assert_false(AgentTiers.due(AgentTiers.FAR, 12, 3))
