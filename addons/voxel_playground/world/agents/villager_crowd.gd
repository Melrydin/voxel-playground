class_name VillagerCrowd
extends Node3D
## Every villager of one body type as one MultiMesh, posed by villager.gdshader from the baked
## bone texture. Allocated once at capacity like HerdView; only visible_instance_count moves.

const SHADER := preload("res://addons/voxel_playground/voxel/shaders/villager.gdshader")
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
var _layer: AgentLayer
## Each villager's clip offset, hashed once: the hash per villager per frame cost a millisecond
## at a thousand.
var _offsets := PackedFloat32Array()


func bind(herd: Herd, baked: BakedVillager, ground: Callable, use_crowd_mesh: bool = false) -> void:
	_herd = herd
	_baked = baked
	_ground = ground
	var coarse := use_crowd_mesh and baked.crowd_mesh != null
	_layer = AgentLayer.new(baked.crowd_mesh if coarse else baked.mesh, capacity, not coarse)
	_layer.material_override = make_material(baked)
	add_child(_layer)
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
	return _layer.buffer


func sync(bounds: Rect2 = Rect2()) -> void:
	var count := 0
	for index in mini(_herd.size(), capacity):
		if bounds.has_area() and not bounds.has_point(_herd.positions[index]):
			continue
		_write(count, index)
		count += 1
	_layer.upload(count)


func _write(slot: int, index: int) -> void:
	var point := _herd.positions[index]
	var custom := _layer.write_transform(slot, point, _herd.headings[index], _ground.call(point))
	var clip := clip_for(_herd.speeds[index], _herd.actions[index])
	var rows: Vector3i = _baked.clips.get(clip, Vector3i(0, 1, 1))
	_layer.buffer[custom] = rows.x
	_layer.buffer[custom + 1] = rows.y
	_layer.buffer[custom + 2] = _offsets[index]
	_layer.buffer[custom + 3] = playback_speed(clip, _herd.speeds[index])


static func clip_for(speed: float, action: int) -> String:
	if speed < IDLE_BELOW:
		if action == Herd.Action.WORK:
			return "work"
		return "wave" if action == Herd.Action.WAVE else "idle"
	return "walk" if speed < RUN_FROM else "run"


static func playback_speed(clip: String, speed: float) -> float:
	match clip:
		"walk":
			return speed / WALK_CLIP_SPEED
		"run":
			return speed / RUN_CLIP_SPEED
	return 1.0
