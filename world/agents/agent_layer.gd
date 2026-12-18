class_name AgentLayer
extends MultiMeshInstance3D
## A 3 × 4 transform in row order followed by four shader-specific floats per agent.
const STRIDE := 16

var buffer := PackedFloat32Array()


func _init(mesh: Mesh, capacity: int, cast_shadows: bool) -> void:
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_custom_data = true
	multimesh.mesh = mesh
	multimesh.instance_count = capacity
	multimesh.visible_instance_count = 0
	buffer.resize(capacity * STRIDE)
	if not cast_shadows:
		cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func upload(count: int) -> void:
	if count > 0:
		multimesh.buffer = buffer
	multimesh.visible_instance_count = count


## Turned about +y by the heading, so heading 0 faces +z.
func write_transform(slot: int, point: Vector2, heading: float, height: float) -> int:
	var cosine := cos(heading)
	var sine := sin(heading)
	var at := slot * STRIDE
	buffer[at] = cosine
	buffer[at + 2] = sine
	buffer[at + 3] = point.x
	buffer[at + 5] = 1.0
	buffer[at + 7] = height
	buffer[at + 8] = -sine
	buffer[at + 10] = cosine
	buffer[at + 11] = point.y
	return at + 12
