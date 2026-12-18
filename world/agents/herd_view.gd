class_name HerdView
extends Node3D
## Draws one herd as two MultiMeshes: near and mid agents with the full mesh, far agents with
## the half-resolution copy. Both are allocated once at capacity; the herd's size only moves
## visible_instance_count, since changing instance_count reallocates the buffer. Each sync
## sends one packed buffer per layer instead of two server calls per agent.

@export var capacity: int = 1000

var _herd: Herd
var _ground: Callable
var _near: AgentLayer
var _far: AgentLayer


func bind(
	herd: Herd, mesh: Mesh, lod_mesh: Mesh, ground: Callable, cast_shadows: bool = true
) -> void:
	_herd = herd
	_ground = ground
	_near = AgentLayer.new(mesh, capacity, cast_shadows)
	_near.name = "Near"
	add_child(_near)
	_far = AgentLayer.new(lod_mesh, capacity, cast_shadows)
	_far.name = "Far"
	add_child(_far)


func near_multimesh() -> MultiMesh:
	return _near.multimesh


func far_multimesh() -> MultiMesh:
	return _far.multimesh


## What the last sync sent to the near layer; the headless renderer keeps no copy to read.
func near_buffer() -> PackedFloat32Array:
	return _near.buffer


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
			_write(_far, far_count, index)
			far_count += 1
		else:
			_write(_near, near_count, index)
			near_count += 1
	_near.upload(near_count)
	_far.upload(far_count)


func _write(layer: AgentLayer, slot: int, index: int) -> void:
	var point := _herd.positions[index]
	var custom := layer.write_transform(slot, point, _herd.headings[index], _ground.call(point))
	layer.buffer[custom] = fposmod(_herd.phases[index], 1.0)
	layer.buffer[custom + 1] = _herd.speeds[index]
	# The agent's index, not its slot: slots reshuffle when agents change tier.
	layer.buffer[custom + 2] = index
