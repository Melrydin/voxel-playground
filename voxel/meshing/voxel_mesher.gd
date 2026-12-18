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
const NATIVE_CLASS := NativeExtension.MESHER_CLASS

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

static var _has_neighbour_build: bool = NativeExtension.has_native_method(
	NATIVE_CLASS, &"build_arrays_from_neighbours"
)
static var _missing_library_warned := false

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


static func backend_id() -> String:
	return NativeExtension.backend_id()


## Native-only: the GDScript mesher is gone. Without the library (or its neighbour method, which
## an older build lacks) this warns once and returns empty surfaces, so a missing build shows up
## as empty terrain instead of a thread crash.
static func build_chunk_arrays(
	grid: VoxelGrid, palette: VoxelPalette, key: Vector3i, voxel_size: float
) -> Dictionary:
	if not NativeExtension.is_loaded() or not _has_neighbour_build:
		_warn_missing_library()
		return {"opaque": [], "emissive": [], "water": []}
	return ClassDB.class_call_static(
		NATIVE_CLASS,
		&"build_arrays_from_neighbours",
		neighbour_chunks(grid, key),
		PaletteTable.new(palette).to_dictionaries(),
		_face_table.duplicate_for_thread().to_dictionaries(),
		voxel_size
	)


static func _warn_missing_library() -> void:
	if _missing_library_warned:
		return
	_missing_library_warned = true
	Log.error(
		"voxel_native is not loaded or too old (build it, see native/README.md); meshing needs it",
		"VoxelMesher"
	)


static func make_face_table_copy() -> FaceTable:
	return _face_table.duplicate_for_thread()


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


static func neighbour_chunks(grid: VoxelGrid, key: Vector3i) -> Array[PackedByteArray]:
	var neighbours: Array[PackedByteArray] = []
	for dz in range(-1, 2):
		for dy in range(-1, 2):
			for dx in range(-1, 2):
				neighbours.append(grid.get_chunk(key + Vector3i(dx, dy, dz)))
	return neighbours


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
