class_name VoxelWorld
extends WorldView
## The addon's ready-made world scene: instance
## res://addons/voxel-mesher/scenes/voxel_world.tscn as your main scene and set `params` to
## your own WorldParams subclass. The root forwards its settings to the generator at runtime.

@export var params: WorldParams
## Your asset packs; empty leaves the generator's own default.
@export var asset_folders: Array[String] = []


func _enter_tree() -> void:
	super._enter_tree()
	_apply_exports()


func _ready() -> void:
	_centre_camera()
	super._ready()


## A camera left at the origin would look at the map's corner; --target still wins.
func _centre_camera() -> void:
	var world := _generator.params
	if world == null or _camera.target.x != 0.0 or _camera.target.z != 0.0:
		return
	var middle := world.world_size() * world.voxel_size * 0.5
	_camera.target = Vector3(middle, _camera.target.y, middle)


## Forwards the root's exports to the children; this runs before their _ready, where the
## generator reads its params, so a host only fills in the root instance.
func _apply_exports() -> void:
	var generator := $WorldGenerator as WorldGenerator
	if params != null:
		generator.params = params
	if not asset_folders.is_empty():
		generator.asset_folders = asset_folders
