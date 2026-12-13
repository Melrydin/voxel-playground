class_name NpcDriver
## Steps one villager: far away it stands at its schedule's current stop; near it walks the
## stops in order with its NpcWalker, and works a while at each.

const PAUSE_MIN := 3.0
const PAUSE_MAX := 7.0
const TURN_RATE := 8.0
const SALT_PAUSE := 43


static func step(
	herd: Herd,
	index: int,
	walker: NpcWalker,
	schedule: NpcSchedule,
	walk: WalkMap,
	astar: AStarGrid2D,
	delta: float,
	hour: float
) -> void:
	herd.speeds[index] = 0.0
	if herd.tiers[index] == AgentTiers.FAR:
		herd.positions[index] = schedule.place_at(hour)
		walker.plan(astar, walk, herd.positions[index], herd.positions[index])
		return
	if herd.waits[index] > 0.0:
		herd.waits[index] -= delta
		return
	herd.actions[index] = VillagerCrowd.ACTION_NONE
	if walker.waiting:
		# The next stop, not the same: a walkable stop can still be closed in, like the pen.
		if walker.retry_due(delta):
			_head_for_next_stop(herd, index, walker, schedule, walk, astar)
		return
	if walker.arrived():
		_head_for_next_stop(herd, index, walker, schedule, walk, astar)
		return
	_walk(herd, index, walker, delta)


static func _head_for_next_stop(
	herd: Herd,
	index: int,
	walker: NpcWalker,
	schedule: NpcSchedule,
	walk: WalkMap,
	astar: AStarGrid2D
) -> void:
	walker.stop_index += 1
	walker.plan(astar, walk, herd.positions[index], schedule.stop_point(walker.stop_index))


static func _walk(herd: Herd, index: int, walker: NpcWalker, delta: float) -> void:
	var before := herd.positions[index]
	var after := walker.advance(herd.walk_speed * delta)
	herd.positions[index] = after
	var moved := after - before
	if moved.length() > 0.0001:
		herd.speeds[index] = moved.length() / maxf(delta, 0.0001)
		var facing := atan2(moved.x, moved.y)
		herd.headings[index] = lerp_angle(
			herd.headings[index], facing, minf(1.0, delta * TURN_RATE)
		)
	if walker.arrived():
		var unit := WorldHash.unit(index, walker.stop_index, 0, SALT_PAUSE)
		herd.waits[index] = lerpf(PAUSE_MIN, PAUSE_MAX, unit)
		herd.actions[index] = VillagerCrowd.ACTION_WORK
