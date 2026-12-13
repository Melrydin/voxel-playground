class_name AgentSimulation
## Steps a herd: each agent walks to its goal, keeps its distance from the others, turns at
## blocked cells and stands a while at every goal before it picks the next.

## Gait cycles per metre walked.
const GAIT := 1.6
const SEPARATION := 0.6
## Neighbours one agent pushes away from; a pile of hundreds costs no more than this.
const MAX_NEIGHBOURS := 8
const PUSH_SPEED := 0.8
const ARRIVE := 0.25
const WANDER := 4.0
const WAIT_MIN := 1.0
const WAIT_MAX := 6.0
const TURN_RATE := 6.0
## Longer than this unsimulated, an agent is moved along its goal line instead of stepped.
const MAX_STEP := 1.0
const GOAL_TRIES := 4
const SALT_GOAL_X := 1
const SALT_GOAL_Z := 2
const SALT_WAIT := 3


static func step_herd(
	herd: Herd, spatial: SpatialHash, walk: WalkMap, delta: float, frame: int, world_seed: int
) -> void:
	for index in herd.size():
		herd.pending[index] += delta
		if not AgentTiers.due(herd.tiers[index], frame, index):
			continue
		var elapsed := herd.pending[index]
		herd.pending[index] = 0.0
		if elapsed > MAX_STEP:
			_catch_up(herd, walk, index, elapsed, frame, world_seed)
		else:
			_step_agent(herd, spatial, walk, index, elapsed, frame, world_seed)


## Where a far agent would be after walking elapsed seconds straight to its goal.
static func project_far(herd: Herd, index: int, elapsed: float) -> void:
	var position := herd.positions[index]
	herd.positions[index] = position.move_toward(herd.goals[index], herd.walk_speed * elapsed)


## project_far, unless the straight line ends somewhere the agent may not stand (across the
## river): then it stays and turns to a new goal.
static func _catch_up(
	herd: Herd, walk: WalkMap, index: int, elapsed: float, frame: int, world_seed: int
) -> void:
	var before := herd.positions[index]
	project_far(herd, index, elapsed)
	if not _may_stand(herd, walk, herd.positions[index]):
		herd.positions[index] = before
		_pick_goal(herd, walk, index, frame, world_seed)


static func _step_agent(
	herd: Herd,
	spatial: SpatialHash,
	walk: WalkMap,
	index: int,
	delta: float,
	frame: int,
	world_seed: int
) -> void:
	var position := herd.positions[index]
	var desired := _desired_velocity(herd, walk, index, delta, frame, world_seed)
	var move := (desired + _push(herd, spatial, index) * PUSH_SPEED) * delta
	var next := position + move
	if move == Vector2.ZERO or not _may_stand(herd, walk, next):
		herd.speeds[index] = 0.0
		if desired != Vector2.ZERO:
			_pick_goal(herd, walk, index, frame, world_seed)
		return
	herd.positions[index] = next
	herd.speeds[index] = move.length() / maxf(delta, 0.0001)
	herd.phases[index] += move.length() * GAIT
	var facing := atan2(move.x, move.y)
	herd.headings[index] = lerp_angle(herd.headings[index], facing, minf(1.0, delta * TURN_RATE))


static func _desired_velocity(
	herd: Herd, walk: WalkMap, index: int, delta: float, frame: int, world_seed: int
) -> Vector2:
	if herd.waits[index] > 0.0:
		herd.waits[index] -= delta
		return Vector2.ZERO
	var to_goal := herd.goals[index] - herd.positions[index]
	if to_goal.length() < ARRIVE:
		_pick_goal(herd, walk, index, frame, world_seed)
		herd.waits[index] = lerpf(
			WAIT_MIN, WAIT_MAX, WorldHash.unit(world_seed, index, frame, SALT_WAIT)
		)
		return Vector2.ZERO
	return to_goal.normalized() * herd.walk_speed


static func _push(herd: Herd, spatial: SpatialHash, index: int) -> Vector2:
	var position := herd.positions[index]
	var push := Vector2.ZERO
	for other in spatial.near(position, SEPARATION, MAX_NEIGHBOURS):
		if other == index:
			continue
		var away := position - herd.positions[other]
		var distance := away.length()
		if distance < 0.001:
			away = Vector2.from_angle(index * 2.399)
		push += away.normalized() * (SEPARATION - distance) / SEPARATION
	return push


static func _may_stand(herd: Herd, walk: WalkMap, point: Vector2) -> bool:
	if herd.home.has_area() and not herd.home.has_point(point):
		return false
	return walk.is_walkable(point)


static func _pick_goal(herd: Herd, walk: WalkMap, index: int, frame: int, world_seed: int) -> void:
	var position := herd.positions[index]
	herd.goals[index] = position
	for attempt in GOAL_TRIES:
		var salt := attempt * 16
		var offset := Vector2(
			WorldHash.unit(world_seed, index, frame, SALT_GOAL_X + salt) * 2.0 - 1.0,
			WorldHash.unit(world_seed, index, frame, SALT_GOAL_Z + salt) * 2.0 - 1.0
		)
		var goal := position + offset * WANDER
		if _may_stand(herd, walk, goal):
			herd.goals[index] = goal
			return
