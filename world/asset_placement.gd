@tool
class_name AssetPlacement
extends RefCounted
## One placed voxel asset: which one, where its pivot sits and how it is turned.

var asset: StringName
var position: Vector3i
## Turns about the vertical axis in steps of 90°, 0..3.
var quarter_turns: int


func _init(asset_name: StringName, at: Vector3i, turns: int) -> void:
	asset = asset_name
	position = at
	quarter_turns = turns
