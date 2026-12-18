@tool
class_name SpawnBudget
extends RefCounted
## How many finished regions the streamer may put into the scene in one frame. Each spawn builds a
## mesh on the main thread, so two in one frame can double a hitch; a time limit stops after the
## region that used it up, while the first region of a frame always goes, so the queue never starves.


## `limit_us` 0 keeps the plain cap, as before the budget existed.
static func allows(spawned: int, elapsed_us: int, limit_us: int, cap: int) -> bool:
	if spawned >= cap:
		return false
	if spawned == 0 or limit_us <= 0:
		return true
	return elapsed_us < limit_us
