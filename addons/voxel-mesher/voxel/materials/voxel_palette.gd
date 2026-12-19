@tool
class_name VoxelPalette
extends Resource
## Ordered material list. A voxel stores its material as id = index + 1; id 0 is empty space.

const MAX_MATERIALS := 255

@export var materials: Array[VoxelMaterialDef] = []
## The season palette column each id reads, index 0 included; empty when the ids are the world
## palette's own. An asset loaded from a file keeps its local ids and fills this.
@export var color_ids: PackedInt32Array = PackedInt32Array()

var _ids_by_name: Dictionary[StringName, int] = {}


func add(definition: VoxelMaterialDef) -> int:
	if materials.size() >= MAX_MATERIALS:
		VoxelLog.error("VoxelPalette is full", "Palette")
		return 0
	materials.append(definition)
	_ids_by_name[definition.name] = materials.size()
	return materials.size()


func id_of(material_name: StringName) -> int:
	if _ids_by_name.size() != materials.size():
		_rebuild_index()
	if not _ids_by_name.has(material_name):
		VoxelLog.error("Unknown voxel material: %s" % material_name, "Palette")
		return 0
	return _ids_by_name[material_name]


func has(material_name: StringName) -> bool:
	if _ids_by_name.size() != materials.size():
		_rebuild_index()
	return _ids_by_name.has(material_name)


func color_id_of(id: int) -> int:
	return color_ids[id] if id < color_ids.size() else id


func get_def(id: int) -> VoxelMaterialDef:
	return materials[id - 1]


func _rebuild_index() -> void:
	_ids_by_name.clear()
	for index in materials.size():
		_ids_by_name[materials[index].name] = index + 1


## Builds the name index now instead of lazily on the first lookup, so that worker threads
## (streamed region builds) only ever read it.
func index_names() -> void:
	_rebuild_index()


static func build_default() -> VoxelPalette:
	var palette := VoxelPalette.new()
	var solid := VoxelMaterialDef.new()
	solid.name = &"solid"
	palette.add(solid)
	return palette
