@tool
class_name WorldHash
## Random numbers as a pure function of seed, position and a per-use salt: any part of the
## world can be built alone and still match a full build. Same primes as hash_cell in
## voxel.gdshader.

const MASK := 0xFFFFFFFF
const POSITIVE := 0x7FFFFFFF
const UNIT_SCALE := 1.0 / 2147483648.0


static func hash_int(world_seed: int, x: int, z: int, salt: int) -> int:
	var value := _mix((world_seed * 83492791) ^ (salt * 2654435761))
	value = _mix(value ^ (x * 73856093))
	value = _mix(value ^ (z * 19349663))
	return value & POSITIVE


## In [0, 1).
static func unit(world_seed: int, x: int, z: int, salt: int) -> float:
	return hash_int(world_seed, x, z, salt) * UNIT_SCALE


## Inclusive of both ends.
static func range_int(world_seed: int, x: int, z: int, salt: int, low: int, high: int) -> int:
	return low + hash_int(world_seed, x, z, salt) % (high - low + 1)


static func _mix(value: int) -> int:
	value &= MASK
	value = ((value ^ (value >> 16)) * 0x45D9F3B) & MASK
	value = ((value ^ (value >> 16)) * 0x45D9F3B) & MASK
	return value ^ (value >> 16)
