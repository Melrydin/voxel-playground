class_name AgentTiers
## How often each agent is simulated, by its distance to the camera's focus.

const NEAR := 0
const MID := 1
const FAR := 2
## Mid agents are stepped on every MID_INTERVAL-th frame, spread over the frames by index.
const MID_INTERVAL := 15


static func assign(herd: Herd, focus: Vector2, near_m: float, mid_m: float) -> void:
	var near_squared := near_m * near_m
	var mid_squared := mid_m * mid_m
	for index in herd.size():
		var distance_squared := herd.positions[index].distance_squared_to(focus)
		if distance_squared < near_squared:
			herd.tiers[index] = NEAR
		elif distance_squared < mid_squared:
			herd.tiers[index] = MID
		else:
			herd.tiers[index] = FAR


static func due(tier: int, frame: int, index: int, near_interval: int = 1) -> bool:
	if tier == NEAR:
		return (frame + index) % near_interval == 0
	if tier == MID:
		return (frame + index) % MID_INTERVAL == 0
	return false
