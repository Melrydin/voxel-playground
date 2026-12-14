extends RefCounted
## Builds the rigid voxel crowd mesh offline from the bind-pose surface.

const VOXEL_METRES := 0.05
const CROWD_SCALE := 4


class BoneGrid:
	var grid := VoxelGrid.new()
	var palette := VoxelPalette.new()
	var colors: Dictionary[int, int] = {}

	func set_cell(cell: Vector3i, color: Color) -> void:
		var key := color.to_rgba32()
		if not colors.has(key):
			var material := VoxelMaterialDef.new()
			material.name = StringName("%08x" % key)
			material.color = color
			colors[key] = palette.add(material)
		grid.set_voxel(cell, colors[key])


static func build_crowd_mesh(source: ArrayMesh) -> ArrayMesh:
	var samples := _sample_cells(source.surface_get_arrays(0))
	var groups: Dictionary[Vector3i, Array] = {}
	for cell in samples:
		var coarse := Vector3i((Vector3(cell) / CROWD_SCALE).floor())
		groups.get_or_add(coarse, []).append(samples[cell])
	var bones: Dictionary[int, BoneGrid] = {}
	for cell in groups:
		var sample := _choose_sample(groups[cell])
		if not bones.has(sample.bone):
			bones[sample.bone] = BoneGrid.new()
		bones[sample.bone].set_cell(cell, sample.color)
	return _mesh_bones(bones)


static func _sample_cells(surface: Array) -> Dictionary[Vector3i, Dictionary]:
	var vertices: PackedVector3Array = surface[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = surface[Mesh.ARRAY_NORMAL]
	var colors: PackedColorArray = surface[Mesh.ARRAY_COLOR]
	var bones: PackedVector2Array = surface[Mesh.ARRAY_TEX_UV]
	var indices: PackedInt32Array = surface[Mesh.ARRAY_INDEX]
	var cells: Dictionary[Vector3i, Dictionary] = {}
	for index in range(0, indices.size(), 3):
		var first := indices[index]
		var point := (
			(vertices[first] + vertices[indices[index + 1]] + vertices[indices[index + 2]]) / 3.0
		)
		var cell := Vector3i((point / VOXEL_METRES - normals[first] * 0.5).floor())
		cells[cell] = {"bone": int(bones[first].x), "color": colors[first]}
	return cells


static func _choose_sample(group: Array) -> Dictionary:
	var counts: Dictionary[int, int] = {}
	var selected := -1
	for sample: Dictionary in group:
		var bone: int = sample.bone
		counts[bone] = counts.get(bone, 0) + 1
		if counts[bone] > counts.get(selected, 0):
			selected = bone
	var color := Color(0, 0, 0, 0)
	for sample: Dictionary in group:
		if sample.bone == selected:
			color += sample.color
	return {"bone": selected, "color": color / counts[selected]}


static func _mesh_bones(bones: Dictionary[int, BoneGrid]) -> ArrayMesh:
	var parts: Array[Dictionary] = []
	var offsets := PackedVector3Array()
	var size := VOXEL_METRES * CROWD_SCALE
	for bone in bones:
		var voxels := bones[bone]
		for key in voxels.grid.chunk_keys():
			var chunk := VoxelMesher.build_chunk_arrays(voxels.grid, voxels.palette, key, size)
			_apply_skin(chunk.opaque, bone, voxels.palette)
			parts.append(chunk)
			offsets.append(Vector3(key * VoxelGrid.CHUNK_SIZE) * size)
	return VoxelMeshArrays.build_mesh(VoxelMeshArrays.merge_arrays(parts, offsets), null, null)


static func _apply_skin(surface: Array, bone: int, palette: VoxelPalette) -> void:
	if surface.is_empty():
		return
	var colors: PackedColorArray = surface[Mesh.ARRAY_COLOR]
	var uv: PackedVector2Array = surface[Mesh.ARRAY_TEX_UV]
	for index in uv.size():
		colors[index] = palette.get_def(int(uv[index].y)).color
		uv[index] = Vector2(bone, 0)
	surface[Mesh.ARRAY_COLOR] = colors
	surface[Mesh.ARRAY_TEX_UV] = uv
