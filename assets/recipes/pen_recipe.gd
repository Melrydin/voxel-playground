@tool
class_name PenRecipe
extends RefCounted
## A rectangular sheep pen of split-rail fence with a closed board gate on its -x side. The
## pivot is the middle of the pen on the ground. Posts and rails are at least two voxels
## thick, so they survive the half-resolution copy.

const HALF := Vector2i(70, 50)
const POST_SPACING := 20
const POST_TOP := 22
const RAILS: Array[Vector2i] = [Vector2i(7, 9), Vector2i(15, 17)]
const GATE_HALF := 10

var grid := VoxelGrid.new()
var _post: int
var _rail: int
var _gate: int


func _init(palette: VoxelPalette) -> void:
	_post = palette.id_of(&"log_dark")
	_rail = palette.id_of(&"log")
	_gate = palette.id_of(&"wood_door")


func build() -> VoxelGrid:
	var line := HALF - Vector2i(2, 2)
	for x in [-line.x, line.x]:
		_build_side(Vector3i(x, 0, -line.y), Vector3i(0, 0, 1), line.y * 2)
	for z in [-line.y, line.y]:
		_build_side(Vector3i(-line.x, 0, z), Vector3i(1, 0, 0), line.x * 2)
	_build_gate(-line.x)
	return grid


## Posts every POST_SPACING voxels from start along direction, rails between them.
func _build_side(start: Vector3i, direction: Vector3i, length: int) -> void:
	var across := Vector3i(direction.z, 0, direction.x)
	for rail in RAILS:
		_fill_band(start, direction, across, length, rail)
	var posts := range(0, length, POST_SPACING)
	# The side need not be a whole number of spacings; the corner gets its post anyway.
	posts.append(length)
	for along: int in posts:
		var foot := start + direction * along - Vector3i(1, 0, 1)
		grid.fill_box(foot, foot + Vector3i(2, POST_TOP, 2), _post)


func _fill_band(
	start: Vector3i, direction: Vector3i, across: Vector3i, length: int, rail: Vector2i
) -> void:
	var low := start + Vector3i(0, rail.x, 0) - across
	var high := start + direction * length + Vector3i(0, rail.y, 0)
	grid.fill_box(low, high, _rail)


## Vertical boards closing the opening between two posts, crossed by a diagonal brace.
func _build_gate(x: int) -> void:
	grid.fill_box(Vector3i(x - 1, 3, -GATE_HALF), Vector3i(x, POST_TOP - 3, GATE_HALF), _gate)
	for z in range(-GATE_HALF, GATE_HALF + 1):
		var y := 3 + roundi(float(z + GATE_HALF) / (GATE_HALF * 2) * (POST_TOP - 7))
		grid.fill_box(Vector3i(x - 2, y, z), Vector3i(x - 2, y + 2, z), _post)
	for post_z in [-GATE_HALF - 2, GATE_HALF + 1]:
		grid.fill_box(Vector3i(x - 1, 0, post_z), Vector3i(x + 1, POST_TOP + 2, post_z + 2), _post)
