@tool
class_name GoxWriter
## Writes a voxel asset as a Goxel .gox file (format version 2, read from Goxel's
## src/formats/gox.c), so objects of any size can be opened in Goxel. Only BL16 blocks and
## one layer are written; Goxel fills in camera, light and material defaults itself.

const VERSION := 2
const BLOCK := 16
const BLOCK_BYTES := BLOCK * BLOCK * BLOCK * 4


static func save_file(asset: VoxelAsset, path: String) -> Error:
	var blocks := _collect_blocks(asset)
	var positions: Array[Vector3i] = blocks.keys()
	positions.sort_custom(_block_before)
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	file.store_buffer("GOX ".to_ascii_buffer())
	file.store_32(VERSION)
	for position in positions:
		_store_chunk(file, "BL16", _block_png(blocks[position]))
	_store_chunk(file, "LAYR", _layer_data(asset.name, positions))
	file.close()
	return OK


## Goxel is Z-up: our (x, y, z) becomes the cell (x, -1 - z, y), which keeps handedness.
static func goxel_cell(position: Vector3i) -> Vector3i:
	return Vector3i(position.x, -1 - position.z, position.y)


static func _collect_blocks(asset: VoxelAsset) -> Dictionary[Vector3i, PackedByteArray]:
	var colors := _material_colors(asset.palette)
	var blocks: Dictionary[Vector3i, PackedByteArray] = {}
	for key in asset.grid.chunk_keys():
		var data := asset.grid.get_chunk(key)
		var origin := key * VoxelGrid.CHUNK_SIZE
		for index in data.size():
			var color: PackedByteArray = colors[data[index]]
			if color.is_empty():
				continue
			var cell := goxel_cell(origin + VoxelGrid.position_of_index(index))
			var block := Vector3i(cell.x >> 4, cell.y >> 4, cell.z >> 4) * BLOCK
			if not blocks.has(block):
				blocks[block] = PackedByteArray()
				blocks[block].resize(BLOCK_BYTES)
			var local := cell - block
			var at := 4 * (local.x + BLOCK * local.y + BLOCK * BLOCK * local.z)
			for channel in 4:
				blocks[block][at + channel] = color[channel]
	return blocks


## RGBA bytes per palette id; empty for air and for hidden filler, which is never exported.
static func _material_colors(palette: VoxelPalette) -> Array[PackedByteArray]:
	var colors: Array[PackedByteArray] = [PackedByteArray()]
	for definition in palette.materials:
		var color := definition.color
		var bytes := PackedByteArray([color.r8, color.g8, color.b8, 255])
		colors.append(PackedByteArray() if definition.hidden else bytes)
	while colors.size() <= VoxelPalette.MAX_MATERIALS:
		colors.append(PackedByteArray())
	return colors


static func _block_before(a: Vector3i, b: Vector3i) -> bool:
	if a.z != b.z:
		return a.z < b.z
	if a.y != b.y:
		return a.y < b.y
	return a.x < b.x


static func _block_png(voxels: PackedByteArray) -> PackedByteArray:
	return Image.create_from_data(64, 64, false, Image.FORMAT_RGBA8, voxels).save_png_to_buffer()


static func _layer_data(layer_name: StringName, positions: Array[Vector3i]) -> PackedByteArray:
	var data := PackedByteArray()
	data.append_array(_int32(positions.size()))
	for index in positions.size():
		for value in [index, positions[index].x, positions[index].y, positions[index].z, 0]:
			data.append_array(_int32(value))
	data.append_array(_dict_entry("name", String(layer_name).to_utf8_buffer()))
	data.append_array(_dict_entry("visible", PackedByteArray([1])))
	return data


static func _dict_entry(key: String, value: PackedByteArray) -> PackedByteArray:
	var entry := _int32(key.length())
	entry.append_array(key.to_ascii_buffer())
	entry.append_array(_int32(value.size()))
	entry.append_array(value)
	return entry


static func _int32(value: int) -> PackedByteArray:
	var bytes := PackedByteArray()
	bytes.resize(4)
	bytes.encode_s32(0, value)
	return bytes


## Goxel never checks the CRC field and writes 0 itself.
static func _store_chunk(file: FileAccess, type: String, data: PackedByteArray) -> void:
	file.store_buffer(type.to_ascii_buffer())
	file.store_32(data.size())
	file.store_buffer(data)
	file.store_32(0)
