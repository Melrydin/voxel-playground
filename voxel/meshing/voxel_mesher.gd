@tool
class_name VoxelMesher
extends RefCounted
## Turns one chunk of a VoxelGrid into surface arrays: only faces next to empty space, face
## shade × ambient occlusion as a grey vertex colour (white for glowing and water faces), the
## material's brightness variation in UV.x and its id in UV.y. The shaders look the colour up
## in the season palette and jitter each cube's brightness by its position.
## build_chunk_arrays only reads, so it is safe to run on worker threads.

const AO_CURVE: Array[float] = [0.45, 0.65, 0.83, 1.0]
const SIZE := VoxelGrid.CHUNK_SIZE
const PADDED := SIZE + 2
const STRIDE_Y := PADDED
const STRIDE_Z := PADDED * PADDED
const NATIVE_CLASS := &"VoxelMesherNative"
const NATIVE_DESCRIPTOR := "res://native/bin/voxel_native.gdextension.cfg"
const NATIVE_LIBRARY := "res://native/bin/libvoxel_native.linux.template_%s.x86_64.so"

# normal, u, v, shade per face; u × v = −normal, so the corner order below winds
# clockwise seen from outside, which is Godot's front face.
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

static var _native_id := _read_native_id()
static var use_native := not _native_id.is_empty()

# Built once at class load, before any worker thread reads it. Each chunk works on its
# own duplicate: shared RefCounted objects or shared array buffers make every worker
# thread fight over the same reference counters and run several times slower.
static var _face_table: FaceTable = _make_face_table()


## Everything the hot loop needs about the six face directions, as packed numbers.
class FaceTable:
	var normals := PackedVector3Array()
	var normal_offsets := PackedInt32Array()
	var shades := PackedFloat32Array()
	## 4 corner positions per face, relative to the voxel's minimum corner, in voxels.
	var corners := PackedVector3Array()
	## 12 per face: padded-index offsets of side u, side v and the diagonal for each
	## corner, measured from the voxel in front of the face.
	var ao_offsets := PackedInt32Array()
	var ao_curve := PackedFloat32Array(AO_CURVE)

	func to_dictionaries() -> Dictionary:
		return {
			"normals": normals,
			"normal_offsets": normal_offsets,
			"shades": shades,
			"corners": corners,
			"ao_offsets": ao_offsets,
			"ao_curve": ao_curve,
		}

	func duplicate_for_thread() -> FaceTable:
		var copy := FaceTable.new()
		copy.normals = normals.duplicate()
		copy.normal_offsets = normal_offsets.duplicate()
		copy.shades = shades.duplicate()
		copy.corners = corners.duplicate()
		copy.ao_offsets = ao_offsets.duplicate()
		copy.ao_curve = ao_curve.duplicate()
		return copy


## Palette as packed arrays indexed by voxel id.
class PaletteTable:
	var color_ids := PackedInt32Array()
	var variations := PackedFloat32Array()
	var emissive := PackedByteArray()
	var hidden := PackedByteArray()
	var liquid := PackedByteArray()

	func _init(palette: VoxelPalette) -> void:
		color_ids.append(0)
		variations.append(0.0)
		emissive.append(0)
		hidden.append(0)
		liquid.append(0)
		for index in palette.materials.size():
			var definition := palette.materials[index]
			color_ids.append(palette.color_id_of(index + 1))
			variations.append(definition.variation)
			emissive.append(int(definition.emissive))
			hidden.append(int(definition.hidden))
			liquid.append(int(definition.liquid))

	func to_dictionaries() -> Dictionary:
		return {
			"color_ids": color_ids,
			"variations": variations,
			"emissive": emissive,
			"hidden": hidden,
			"liquid": liquid,
		}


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

	## A face stretched over several cubes: corners 1 and 2 move along u, 2 and 3 along v.
	func add_rect(
		base: Vector3,
		faces: FaceTable,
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


class ChunkContext:
	var padded: PackedByteArray
	var origin: Vector3i
	var faces: FaceTable
	var palette: PaletteTable
	var voxel_size: float
	var opaque := SurfaceBuilder.new()
	var emissive := SurfaceBuilder.new()
	var water := SurfaceBuilder.new()
	var greedy := GreedyFaces.new()


static func backend_id() -> String:
	return _native_id if is_native_enabled() else "gdscript"


static func is_native_enabled() -> bool:
	return use_native and not _native_id.is_empty()


static func has_native_binary() -> bool:
	if not OS.has_feature("linux") or not OS.has_feature("x86_64"):
		return false
	var mode := "debug" if OS.is_debug_build() else "release"
	return (
		FileAccess.file_exists(NATIVE_DESCRIPTOR) and FileAccess.file_exists(NATIVE_LIBRARY % mode)
	)


static func _read_native_id() -> String:
	# Autodiscovery attempts to open missing libraries before the script can fall back.
	if not ClassDB.class_exists(NATIVE_CLASS) and has_native_binary():
		GDExtensionManager.load_extension(NATIVE_DESCRIPTOR)
	if (
		not ClassDB.class_exists(NATIVE_CLASS)
		or not ClassDB.class_has_method(NATIVE_CLASS, &"build_arrays")
	):
		return ""
	return "native-%s" % ClassDB.class_call_static(NATIVE_CLASS, &"version")


static func build_chunk_arrays(
	grid: VoxelGrid, palette: VoxelPalette, key: Vector3i, voxel_size: float
) -> Dictionary:
	if is_native_enabled():
		return _build_native_arrays(grid, palette, key, voxel_size)
	return build_chunk_arrays_gdscript(grid, palette, key, voxel_size)


static func _build_native_arrays(
	grid: VoxelGrid, palette: VoxelPalette, key: Vector3i, voxel_size: float
) -> Dictionary:
	var chunk := grid.get_chunk(key)
	var padded := PackedByteArray() if chunk.is_empty() else build_padded(grid, key)
	var materials := PaletteTable.new(palette)
	var faces := _face_table.duplicate_for_thread()
	var result: Dictionary = ClassDB.class_call_static(
		NATIVE_CLASS,
		&"build_arrays",
		padded,
		chunk,
		materials.to_dictionaries(),
		faces.to_dictionaries(),
		voxel_size
	)
	return result


static func build_chunk_arrays_gdscript(
	grid: VoxelGrid, palette: VoxelPalette, key: Vector3i, voxel_size: float
) -> Dictionary:
	var context := ChunkContext.new()
	context.origin = key * SIZE
	context.palette = PaletteTable.new(palette)
	context.faces = _face_table.duplicate_for_thread()
	context.voxel_size = voxel_size
	var chunk := grid.get_chunk(key)
	if not chunk.is_empty():
		context.padded = build_padded(grid, key)
		_mesh_chunk(context, chunk)
		context.greedy.flush(context)
	return {
		"opaque": _scaled(context.opaque, voxel_size),
		"emissive": _scaled(context.emissive, voxel_size),
		"water": _scaled(context.water, voxel_size)
	}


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


static func ao_level(side1: bool, side2: bool, corner: bool) -> int:
	if side1 and side2:
		return 0
	return 3 - int(side1) - int(side2) - int(corner)


static func _make_face_table() -> FaceTable:
	var table := FaceTable.new()
	for face in FACES:
		var normal: Vector3i = face[0]
		table.normals.append(Vector3(normal))
		table.normal_offsets.append(_offset_of(normal))
		table.shades.append(face[3])
		_fill_corners(table, normal, face[1], face[2])
	return table


static func _fill_corners(
	table: FaceTable, normal: Vector3i, u_axis: Vector3i, v_axis: Vector3i
) -> void:
	var center := Vector3(0.5, 0.5, 0.5) + Vector3(normal) * 0.5
	for signs in CORNER_SIGNS:
		var u_step := u_axis * signs.x
		var v_step := v_axis * signs.y
		table.corners.append(center + (Vector3(u_step) + Vector3(v_step)) * 0.5)
		table.ao_offsets.append(_offset_of(u_step))
		table.ao_offsets.append(_offset_of(v_step))
		table.ao_offsets.append(_offset_of(u_step + v_step))


static func _offset_of(step: Vector3i) -> int:
	return step.x + step.y * STRIDE_Y + step.z * STRIDE_Z


static func _scaled(surface: SurfaceBuilder, voxel_size: float) -> Array:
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


## Copies the chunk plus a one-voxel border from its 26 neighbours, row by row, so every
## neighbour and AO lookup in the hot loop is a plain array read.
static func build_padded(grid: VoxelGrid, key: Vector3i) -> PackedByteArray:
	var neighbours: Dictionary[Vector3i, PackedByteArray] = {}
	for dz in range(-1, 2):
		for dy in range(-1, 2):
			for dx in range(-1, 2):
				neighbours[Vector3i(dx, dy, dz)] = grid.get_chunk(key + Vector3i(dx, dy, dz))
	var padded := PackedByteArray()
	for z in range(-1, SIZE + 1):
		for y in range(-1, SIZE + 1):
			padded.append_array(_padded_row(neighbours, y, z))
	return padded


static func _padded_row(
	neighbours: Dictionary[Vector3i, PackedByteArray], y: int, z: int
) -> PackedByteArray:
	var offset_y := floori(y / float(SIZE))
	var offset_z := floori(z / float(SIZE))
	var start := posmod(y, SIZE) * SIZE + posmod(z, SIZE) * SIZE * SIZE
	var left := neighbours[Vector3i(-1, offset_y, offset_z)]
	var middle := neighbours[Vector3i(0, offset_y, offset_z)]
	var right := neighbours[Vector3i(1, offset_y, offset_z)]
	var row := PackedByteArray([0 if left.is_empty() else left[start + SIZE - 1]])
	if middle.is_empty():
		row.resize(SIZE + 1)
	else:
		row.append_array(middle.slice(start, start + SIZE))
	row.append(0 if right.is_empty() else right[start])
	return row


## The exposure test is inlined on purpose: GDScript calls are what limits threaded
## meshing, and most solid voxels are buried and need no call at all.
static func _mesh_chunk(context: ChunkContext, chunk: PackedByteArray) -> void:
	var padded := context.padded
	var hidden := context.palette.hidden
	var index := 0
	for z in SIZE:
		for y in SIZE:
			var row := 1 + (y + 1) * STRIDE_Y + (z + 1) * STRIDE_Z
			for x in SIZE:
				var id := chunk[index]
				index += 1
				var c := row + x
				if (
					id != 0
					and hidden[id] == 0
					and (
						padded[c + 1] == 0
						or padded[c - 1] == 0
						or padded[c + STRIDE_Y] == 0
						or padded[c - STRIDE_Y] == 0
						or padded[c + STRIDE_Z] == 0
						or padded[c - STRIDE_Z] == 0
					)
				):
					_emit_voxel(context, Vector3i(x, y, z), c, id)


## Faces with one AO level at all four corners (and every glowing or water face) go to the
## greedy masks; only faces with uneven AO are drawn on their own.
static func _emit_voxel(context: ChunkContext, local: Vector3i, center: int, id: int) -> void:
	var padded := context.padded
	var faces := context.faces
	var glows := context.palette.emissive[id] != 0 or context.palette.liquid[id] != 0
	for face in 6:
		if padded[center + faces.normal_offsets[face]] != 0:
			continue
		if glows:
			context.greedy.add(face, local, id, 3)
		else:
			_emit_shaded_face(context, local, center, face, id)


static func _emit_shaded_face(
	context: ChunkContext, local: Vector3i, center: int, face: int, id: int
) -> void:
	var padded := context.padded
	var faces := context.faces
	var front := center + faces.normal_offsets[face]
	var offsets := faces.ao_offsets
	var levels := PackedInt32Array()
	for corner in 4:
		var base := face * 12 + corner * 3
		var side_u := padded[front + offsets[base]] != 0
		var side_v := padded[front + offsets[base + 1]] != 0
		var diagonal := padded[front + offsets[base + 2]] != 0
		levels.append(0 if side_u and side_v else 3 - int(side_u) - int(side_v) - int(diagonal))
	if levels.count(levels[0]) == 4:
		context.greedy.add(face, local, id, levels[0])
		return
	var quad_colors := _corner_colors(faces.shades[face], faces, levels)
	var flip := levels[0] + levels[2] < levels[1] + levels[3]
	context.opaque.add_quad(
		Vector3(local),
		faces.corners,
		face,
		faces.normals[face],
		quad_colors,
		Vector2(context.palette.variations[id], context.palette.color_ids[id]),
		flip
	)


static func _corner_colors(
	shade: float, faces: FaceTable, levels: PackedInt32Array
) -> PackedColorArray:
	var quad_colors := PackedColorArray()
	for level in levels:
		var factor := shade * faces.ao_curve[level]
		quad_colors.append(Color(factor, factor, factor))
	return quad_colors
