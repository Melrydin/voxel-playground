@tool
class_name VoxelMeshArrays
extends RefCounted
## Assembles the surface arrays of VoxelMesher into meshes: merges chunk arrays, scales
## them to world size and adds them to an ArrayMesh as opaque, emissive and water surfaces.


class SurfaceBuilder:
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var uvs := PackedVector2Array()
	var indices := PackedInt32Array()

	func add_quad(
		base: Vector3,
		corners: PackedVector3Array,
		face: int,
		normal: Vector3,
		quad_colors: PackedColorArray,
		uv: Vector2,
		flip: bool
	) -> void:
		var first := vertices.size()
		for i in 4:
			vertices.append(base + corners[face * 4 + i])
			normals.append(normal)
			uvs.append(uv)
		colors.append_array(quad_colors)
		if flip:
			indices.append_array([first + 1, first + 2, first + 3, first + 1, first + 3, first])
		else:
			indices.append_array([first, first + 1, first + 2, first, first + 2, first + 3])

	## A quad at explicit positions; the flip bit picks the diagonal like QuadGeometry.corner_order.
	func add_corners(
		positions: PackedVector3Array,
		normal: Vector3,
		quad_colors: PackedColorArray,
		uv: Vector2,
		flip: bool
	) -> void:
		var first := vertices.size()
		for i in 4:
			vertices.append(positions[i])
			normals.append(normal)
			uvs.append(uv)
		colors.append_array(quad_colors)
		for corner in QuadGeometry.corner_order(flip):
			indices.append(first + corner)

	## A face stretched over several cubes: corners 1 and 2 move along u, 2 and 3 along v.
	func add_rect(
		base: Vector3,
		faces: VoxelMesher.FaceTable,
		face: int,
		color: Color,
		uv: Vector2,
		stretch_u: Vector3,
		stretch_v: Vector3
	) -> void:
		var first := vertices.size()
		var stretches := [Vector3.ZERO, stretch_u, stretch_u + stretch_v, stretch_v]
		for i in 4:
			vertices.append(base + faces.corners[face * 4 + i] + stretches[i])
			normals.append(faces.normals[face])
			colors.append(color)
			uvs.append(uv)
		indices.append_array([first, first + 1, first + 2, first, first + 2, first + 3])

	func to_arrays() -> Array:
		if vertices.is_empty():
			return []
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = vertices
		arrays[Mesh.ARRAY_NORMAL] = normals
		arrays[Mesh.ARRAY_COLOR] = colors
		arrays[Mesh.ARRAY_TEX_UV] = uvs
		arrays[Mesh.ARRAY_INDEX] = indices
		return arrays


static func build_mesh(
	arrays: Dictionary,
	opaque_material: Material,
	emissive_material: Material,
	water_material: Material = null
) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	_add_surface(mesh, arrays.opaque, opaque_material, &"opaque")
	_add_surface(mesh, arrays.emissive, emissive_material, &"emissive")
	_add_surface(mesh, arrays.get("water", []), water_material, &"water")
	if mesh.get_surface_count() == 0:
		return null
	return mesh


## Joins chunk arrays from build_chunk_arrays into one, moving part i by offsets[i].
static func merge_arrays(parts: Array[Dictionary], offsets: PackedVector3Array) -> Dictionary:
	var opaque := SurfaceBuilder.new()
	var emissive := SurfaceBuilder.new()
	var water := SurfaceBuilder.new()
	for index in parts.size():
		_append_surface(opaque, parts[index].opaque, offsets[index])
		_append_surface(emissive, parts[index].emissive, offsets[index])
		_append_surface(water, parts[index].get("water", []), offsets[index])
	return {
		"opaque": opaque.to_arrays(), "emissive": emissive.to_arrays(), "water": water.to_arrays()
	}


static func _append_surface(target: SurfaceBuilder, arrays: Array, offset: Vector3) -> void:
	if arrays.is_empty():
		return
	var first := target.vertices.size()
	for vertex: Vector3 in arrays[Mesh.ARRAY_VERTEX]:
		target.vertices.append(vertex + offset)
	target.normals.append_array(arrays[Mesh.ARRAY_NORMAL])
	target.colors.append_array(arrays[Mesh.ARRAY_COLOR])
	target.uvs.append_array(arrays[Mesh.ARRAY_TEX_UV])
	for vertex_index: int in arrays[Mesh.ARRAY_INDEX]:
		target.indices.append(vertex_index + first)


static func scaled(surface: SurfaceBuilder, voxel_size: float) -> Array:
	for i in surface.vertices.size():
		surface.vertices[i] *= voxel_size
	return surface.to_arrays()


static func _add_surface(
	mesh: ArrayMesh, arrays: Array, material: Material, surface_name: StringName
) -> void:
	if arrays.is_empty():
		return
	mesh.add_surface_from_arrays(
		Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, Mesh.ARRAY_FLAG_COMPRESS_ATTRIBUTES
	)
	mesh.surface_set_name(mesh.get_surface_count() - 1, surface_name)
	if material != null:
		mesh.surface_set_material(mesh.get_surface_count() - 1, material)
