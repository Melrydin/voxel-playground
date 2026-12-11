@tool
class_name WallFrame
extends RefCounted
## Local coordinates on one wall: `along` runs across its face, `depth` goes inward from
## the outer surface (negative = in front of it), `height` goes up from the ground line.

var base: Vector3i
var along_direction: Vector3i
var inward_direction: Vector3i


func _init(base_position: Vector3i, along: Vector3i, inward: Vector3i) -> void:
	base = base_position
	along_direction = along
	inward_direction = inward


func at(along: int, depth: int, height: int) -> Vector3i:
	return base + along_direction * along + inward_direction * depth + Vector3i(0, height, 0)
