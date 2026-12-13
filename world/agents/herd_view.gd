class_name HerdView
extends Node3D
## Draws one herd as two MultiMeshes: near and mid agents with the full mesh, far agents with
## the half-resolution copy. Both are allocated once at capacity; the herd's size only moves
## visible_instance_count, since changing instance_count reallocates the buffer. Each sync
## sends one packed buffer per layer instead of two server calls per agent.

## Floats per instance: a 3 × 4 transform, row by row, then the custom colour (gait phase,
## speed, brightness seed).
const STRIDE := 16

@export var capacity: int = 1000

var _herd: Herd
var _ground: Callable
var _near: MultiMeshInstance3D
var _far: MultiMeshInstance3D
var _near_buffer := PackedFloat32Array()
var _far_buffer := PackedFloat32Array()


func bind(
	herd: Herd, mesh: Mesh, lod_mesh: Mesh, ground: Callable, cast_shadows: bool = true
) -> void:
	_herd = herd
	_ground = ground
	_near = _make_layer(mesh, "Near")
	_far = _make_layer(lod_mesh, "Far")
	if not cast_shadows:
		_near.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_far.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_near_buffer.resize(capacity * STRIDE)
	_far_buffer.resize(capacity * STRIDE)


func near_multimesh() -> MultiMesh:
	return _near.multimesh


func far_multimesh() -> MultiMesh:
	return _far.multimesh


## What the last sync sent to the near layer; the headless renderer keeps no copy to read.
func near_buffer() -> PackedFloat32Array:
	return _near_buffer


## The half-resolution copy needs its own material: the cell hash counts its doubled voxels.
func set_materials(near_material: Material, far_material: Material) -> void:
	_near.material_override = near_material
	_far.material_override = far_material


func sync(bounds: Rect2 = Rect2()) -> void:
	var near_count := 0
	var far_count := 0
	for index in mini(_herd.size(), capacity):
		if bounds.has_area() and not bounds.has_point(_herd.positions[index]):
			continue
		if _herd.tiers[index] == AgentTiers.FAR:
			_write(_far_buffer, far_count, index)
			far_count += 1
		else:
			_write(_near_buffer, near_count, index)
			near_count += 1
	_near.multimesh.buffer = _near_buffer
	_far.multimesh.buffer = _far_buffer
	_near.multimesh.visible_instance_count = near_count
	_far.multimesh.visible_instance_count = far_count


## Turned about +y by the heading, so heading 0 faces +z.
func _write(buffer: PackedFloat32Array, slot: int, index: int) -> void:
	var position := _herd.positions[index]
	var heading := _herd.headings[index]
	var cosine := cos(heading)
	var sine := sin(heading)
	var at := slot * STRIDE
	buffer[at] = cosine
	buffer[at + 2] = sine
	buffer[at + 3] = position.x
	buffer[at + 5] = 1.0
	buffer[at + 7] = _ground.call(position)
	buffer[at + 8] = -sine
	buffer[at + 10] = cosine
	buffer[at + 11] = position.y
	buffer[at + 12] = fposmod(_herd.phases[index], 1.0)
	buffer[at + 13] = _herd.speeds[index]
	# The agent's index, not its slot: slots reshuffle when agents change tier.
	buffer[at + 14] = index


func _make_layer(mesh: Mesh, layer_name: String) -> MultiMeshInstance3D:
	var multimesh := MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_custom_data = true
	multimesh.mesh = mesh
	multimesh.instance_count = capacity
	multimesh.visible_instance_count = 0
	var layer := MultiMeshInstance3D.new()
	layer.name = layer_name
	layer.multimesh = multimesh
	add_child(layer)
	return layer
