class_name VillagerBody
extends RefCounted
## One villager body type: its herd with each villager's walker and schedule at the same index.
## Holds no view; the renderer reads the herd.

var herd: Herd
var walkers: Array[NpcWalker] = []
var schedules: Array[NpcSchedule] = []


func _init(species: StringName, walk_speed: float) -> void:
	herd = Herd.new(species)
	herd.walk_speed = walk_speed


## Adds a villager standing at the schedule's first stop; false, and nobody added, when the
## schedule has no stops, so the three arrays keep their indices.
func add(schedule: NpcSchedule, walk: WalkMap, astar: AStarGrid2D) -> bool:
	if schedule.stops.is_empty():
		return false
	var start := schedule.stop_point(0)
	herd.add(start, 0.0)
	var walker := NpcWalker.new()
	walker.plan(astar, walk, start, start)
	walkers.append(walker)
	schedules.append(schedule)
	return true


## Steps every villager that is due: far ones every tick, near and mid ones by their tier.
## Skipped ticks collect in `pending` until the villager is stepped.
func tick(
	delta: float, frame: int, near_interval: int, hour: float, walk: WalkMap, astar: AStarGrid2D
) -> void:
	for index in herd.size():
		herd.pending[index] += delta
		var tier := herd.tiers[index]
		if tier != AgentTiers.FAR and not AgentTiers.due(tier, frame, index, near_interval):
			continue
		var elapsed := herd.pending[index]
		herd.pending[index] = 0.0
		NpcDriver.step(herd, index, walkers[index], schedules[index], walk, astar, elapsed, hour)
