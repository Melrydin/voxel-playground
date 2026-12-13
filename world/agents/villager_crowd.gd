class_name VillagerCrowd
extends Node3D
## Every villager of one body type as one MultiMesh, posed by villager.gdshader from the baked
## bone texture. Allocated once at capacity like HerdView; only visible_instance_count moves.

const SHADER := preload("res://voxel/shaders/villager.gdshader")
const ACTION_NONE := 0
const ACTION_WORK := 1
const ACTION_WAVE := 2
const IDLE_BELOW := 0.1
const RUN_FROM := 2.5
## Metres per second at which the walk clip's feet do not slide.
const WALK_CLIP_SPEED := 1.2
const RUN_CLIP_SPEED := 3.5
## Seconds over which the villagers' clip offsets spread.
const OFFSET_SPREAD := 10.0
const SALT_OFFSET := 41

@export var capacity: int = 1000

var _herd: Herd
var _baked: BakedVillager
var _ground: Callable
var _layer: MultiMeshInstance3D
var _buffer := PackedFloat32Array()
## Each villager's clip offset, hashed once: the hash per villager per frame cost a millisecond
## at a thousand.
var _offsets := PackedFloat32Array()


func bind(herd: Herd, baked: BakedVillager, ground: Callable, use_crowd_mesh: bool = false) -> void:
	_herd = herd
	_baked = baked
	_ground = ground
	var coarse := use_crowd_mesh and baked.crowd_mesh != null
	var multimesh := MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_custom_data = true
	multimesh.mesh = baked.crowd_mesh if coarse else baked.mesh
	multimesh.instance_count = capacity
	multimesh.visible_instance_count = 0
	_layer = MultiMeshInstance3D.new()
	if coarse:
		_layer.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_layer.multimesh = multimesh
	_layer.material_override = make_material(baked)
	add_child(_layer)
	_buffer.resize(capacity * HerdView.STRIDE)
	_offsets.resize(capacity)
	for index in capacity:
		_offsets[index] = WorldHash.unit(0, index, 0, SALT_OFFSET) * OFFSET_SPREAD


static func make_material(baked: BakedVillager) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = SHADER
	material.set_shader_parameter(&"bones", baked.bones)
	material.set_shader_parameter(&"fps", float(baked.fps))
	return material


func multimesh() -> MultiMesh:
	return _layer.multimesh


## What the last sync sent; the headless renderer keeps no copy to read.
func buffer() -> PackedFloat32Array:
	return _buffer


func sync(bounds: Rect2 = Rect2()) -> void:
	var count := 0
	for index in mini(_herd.size(), capacity):
		if bounds.has_area() and not bounds.has_point(_herd.positions[index]):
			continue
		_write(count, index)
		count += 1
	_layer.multimesh.buffer = _buffer
	_layer.multimesh.visible_instance_count = count


func _write(slot: int, index: int) -> void:
	var position := _herd.positions[index]
	var heading := _herd.headings[index]
	var at := slot * HerdView.STRIDE
	_buffer[at] = cos(heading)
	_buffer[at + 2] = sin(heading)
	_buffer[at + 3] = position.x
	_buffer[at + 5] = 1.0
	_buffer[at + 7] = _ground.call(position)
	_buffer[at + 8] = -sin(heading)
	_buffer[at + 10] = cos(heading)
	_buffer[at + 11] = position.y
	var clip := clip_for(_herd.speeds[index], _herd.actions[index])
	var rows: Vector3i = _baked.clips.get(clip, Vector3i(0, 1, 1))
	_buffer[at + 12] = rows.x
	_buffer[at + 13] = rows.y
	_buffer[at + 14] = _offsets[index]
	_buffer[at + 15] = playback_speed(clip, _herd.speeds[index])


static func clip_for(speed: float, action: int) -> String:
	if speed < IDLE_BELOW:
		if action == ACTION_WORK:
			return "work"
		return "wave" if action == ACTION_WAVE else "idle"
	return "walk" if speed < RUN_FROM else "run"


static func playback_speed(clip: String, speed: float) -> float:
	match clip:
		"walk":
			return speed / WALK_CLIP_SPEED
		"run":
			return speed / RUN_CLIP_SPEED
	return 1.0
