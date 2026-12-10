class_name VoxelMesher
extends RefCounted
## Turns one chunk of a VoxelGrid into surface arrays: only faces next to empty space,
## one jittered colour per voxel, and baked per-vertex ambient occlusion.
## build_chunk_arrays only reads, so it is safe to run on worker threads.

const AO_CURVE: Array[float] = [0.45, 0.65, 0.83, 1.0]
const PADDED := VoxelGrid.CHUNK_SIZE + 2
const STRIDE_Y := PADDED
const STRIDE_Z := PADDED * PADDED

# normal, u, v per face; u × v = −normal, so the corner order below winds clockwise
# seen from outside, which is Godot's front face.
const FACES: Array[Array] = [
	[Vector3i(1, 0, 0), Vector3i(0, 0, 1), Vector3i(0, 1, 0), 0.82],
	[Vector3i(-1, 0, 0), Vector3i(0, 1, 0), Vector3i(0, 0, 1), 0.82],
	[Vector3i(0, 1, 0), Vector3i(1, 0, 0), Vector3i(0, 0, 1), 1.0],
	[Vector3i(0, -1, 0), Vector3i(0, 0, 1), Vector3i(1, 0, 0), 0.5],
	[Vector3i(0, 0, 1), Vector3i(0, 1, 0), Vector3i(1, 0, 0), 0.72],
	[Vector3i(0, 0, -1), Vector3i(1, 0, 0), Vector3i(0, 1, 0), 0.72],
]
const CORNER_SIGNS: Array[Vector2i] = [
	Vector2i(-1, -1), Vector2i(1, -1), Vector2i(1, 1), Vector2i(-1, 1)
]


class SurfaceBuilder:
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()

	func add_quad(
		corners: Array[Vector3], normal: Vector3, quad_colors: Array[Color], flip: bool
	) -> void:
		var base := vertices.size()
		for i in 4:
			vertices.append(corners[i])
			normals.append(normal)
			colors.append(quad_colors[i])
		if flip:
			indices.append_array([base + 1, base + 2, base + 3, base + 1, base + 3, base])
		else:
			indices.append_array([base, base + 1, base + 2, base, base + 2, base + 3])

	func to_arrays() -> Array:
		if vertices.is_empty():
			return []
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = vertices
		arrays[Mesh.ARRAY_NORMAL] = normals
		arrays[Mesh.ARRAY_COLOR] = colors
		arrays[Mesh.ARRAY_INDEX] = indices
		return arrays


class ChunkContext:
	var padded: PackedByteArray
	var origin: Vector3i
	var palette: VoxelPalette
	var noise_seed: int
	var voxel_size: float
	var opaque := SurfaceBuilder.new()
	var emissive := SurfaceBuilder.new()


static func build_chunk_arrays(
	grid: VoxelGrid, palette: VoxelPalette, key: Vector3i, noise_seed: int, voxel_size: float
) -> Dictionary:
	var context := ChunkContext.new()
	context.origin = key * VoxelGrid.CHUNK_SIZE
	context.padded = _build_padded(grid, key)
	context.palette = palette
	context.noise_seed = noise_seed
	context.voxel_size = voxel_size
	var chunk := grid.get_chunk(key)
	if not chunk.is_empty():
		_mesh_chunk(context, chunk)
	return {"opaque": context.opaque.to_arrays(), "emissive": context.emissive.to_arrays()}


static func build_mesh(
	arrays: Dictionary, opaque_material: Material, emissive_material: Material
) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	_add_surface(mesh, arrays.opaque, opaque_material)
	_add_surface(mesh, arrays.emissive, emissive_material)
	if mesh.get_surface_count() == 0:
		return null
	return mesh


static func ao_level(side1: bool, side2: bool, corner: bool) -> int:
	if side1 and side2:
		return 0
	return 3 - int(side1) - int(side2) - int(corner)


static func voxel_color(
	palette: VoxelPalette, id: int, position: Vector3i, noise_seed: int
) -> Color:
	var definition := palette.get_def(id)
	var bits := _hash_position(position, noise_seed)
	var brightness := 1.0 + definition.variation * ((bits & 0xFFFF) / 32767.5 - 1.0)
	var hue_shift := (((bits >> 16) & 0xFF) / 127.5 - 1.0) * 0.01
	var color := definition.color
	color = Color.from_hsv(
		fposmod(color.h + hue_shift, 1.0), color.s, clampf(color.v * brightness, 0.0, 1.0)
	)
	return color.srgb_to_linear()


static func _hash_position(position: Vector3i, noise_seed: int) -> int:
	var bits := (
		position.x * 73856093
		^ position.y * 19349663
		^ position.z * 83492791
		^ noise_seed * 2654435761
	)
	bits = (bits ^ (bits >> 13)) * 1274126177
	return (bits ^ (bits >> 16)) & 0x7FFFFFFF


static func _add_surface(mesh: ArrayMesh, arrays: Array, material: Material) -> void:
	if arrays.is_empty():
		return
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	if material != null:
		mesh.surface_set_material(mesh.get_surface_count() - 1, material)


static func _padded_index(x: int, y: int, z: int) -> int:
	return (x + 1) + (y + 1) * STRIDE_Y + (z + 1) * STRIDE_Z


## Copies the chunk plus a one-voxel border from its neighbours, so every neighbour
## and AO lookup in the hot loop is a plain array read.
static func _build_padded(grid: VoxelGrid, key: Vector3i) -> PackedByteArray:
	var padded := PackedByteArray()
	padded.resize(PADDED * PADDED * PADDED)
	var origin := key * VoxelGrid.CHUNK_SIZE
	var chunk := grid.get_chunk(key)
	if not chunk.is_empty():
		_copy_interior(padded, chunk)
	for z in range(-1, PADDED - 1):
		for y in range(-1, PADDED - 1):
			for x in range(-1, PADDED - 1):
				if _is_border(x) or _is_border(y) or _is_border(z):
					padded[_padded_index(x, y, z)] = grid.get_voxel(origin + Vector3i(x, y, z))
	return padded


static func _is_border(coordinate: int) -> bool:
	return coordinate < 0 or coordinate >= VoxelGrid.CHUNK_SIZE


static func _copy_interior(padded: PackedByteArray, chunk: PackedByteArray) -> void:
	var size := VoxelGrid.CHUNK_SIZE
	for z in size:
		for y in size:
			var source := y * size + z * size * size
			var target := _padded_index(0, y, z)
			for x in size:
				padded[target + x] = chunk[source + x]


static func _mesh_chunk(context: ChunkContext, chunk: PackedByteArray) -> void:
	var size := VoxelGrid.CHUNK_SIZE
	var index := 0
	for z in size:
		for y in size:
			for x in size:
				var id := chunk[index]
				index += 1
				if id != 0:
					_emit_voxel(context, Vector3i(x, y, z), id)


static func _emit_voxel(context: ChunkContext, local: Vector3i, id: int) -> void:
	var center := _padded_index(local.x, local.y, local.z)
	var color := Color.BLACK
	var has_color := false
	var definition := context.palette.get_def(id)
	for face: Array in FACES:
		var normal: Vector3i = face[0]
		if context.padded[center + normal.x + normal.y * STRIDE_Y + normal.z * STRIDE_Z] != 0:
			continue
		if not has_color:
			color = voxel_color(context.palette, id, context.origin + local, context.noise_seed)
			has_color = true
		if definition.emissive:
			_emit_glow_face(context, local, face, color)
		else:
			_emit_shaded_face(context, local, face, color)


static func _emit_shaded_face(
	context: ChunkContext, local: Vector3i, face: Array, color: Color
) -> void:
	var levels := _corner_ao_levels(context.padded, local, face)
	var shade: float = face[3]
	var quad_colors: Array[Color] = []
	for level in levels:
		var factor := shade * AO_CURVE[level]
		quad_colors.append(Color(color.r * factor, color.g * factor, color.b * factor))
	var flip := levels[0] + levels[2] < levels[1] + levels[3]
	context.opaque.add_quad(
		_face_corners(context, local, face), Vector3(face[0]), quad_colors, flip
	)


static func _emit_glow_face(
	context: ChunkContext, local: Vector3i, face: Array, color: Color
) -> void:
	var quad_colors: Array[Color] = [color, color, color, color]
	context.emissive.add_quad(
		_face_corners(context, local, face), Vector3(face[0]), quad_colors, false
	)


static func _corner_ao_levels(padded: PackedByteArray, local: Vector3i, face: Array) -> Array[int]:
	var normal: Vector3i = face[0]
	var u_axis: Vector3i = face[1]
	var v_axis: Vector3i = face[2]
	var front := local + normal
	var levels: Array[int] = []
	for signs in CORNER_SIGNS:
		var side_u := _is_solid(padded, front + u_axis * signs.x)
		var side_v := _is_solid(padded, front + v_axis * signs.y)
		var corner := _is_solid(padded, front + u_axis * signs.x + v_axis * signs.y)
		levels.append(ao_level(side_u, side_v, corner))
	return levels


static func _is_solid(padded: PackedByteArray, local: Vector3i) -> bool:
	return padded[_padded_index(local.x, local.y, local.z)] != 0


static func _face_corners(context: ChunkContext, local: Vector3i, face: Array) -> Array[Vector3]:
	var center := Vector3(local) + Vector3(0.5, 0.5, 0.5) + Vector3(face[0]) * 0.5
	var u_half := Vector3(face[1]) * 0.5
	var v_half := Vector3(face[2]) * 0.5
	var corners: Array[Vector3] = []
	for signs in CORNER_SIGNS:
		corners.append((center + u_half * signs.x + v_half * signs.y) * context.voxel_size)
	return corners
