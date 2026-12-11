extends GutTest
## Goxel has no format spec and asserts on malformed input, so these tests pin the layout
## read from its source (src/formats/gox.c, version 2).

const PATH := "user://test_export.gox"

var palette: VoxelPalette


func before_each() -> void:
	palette = DefaultPalette.build()


func after_all() -> void:
	DirAccess.remove_absolute(PATH)


func _asset(voxels: Dictionary) -> VoxelAsset:
	var asset := VoxelAsset.new()
	asset.name = &"sample"
	asset.palette = palette
	for position: Vector3i in voxels:
		asset.grid.set_voxel(position, palette.id_of(voxels[position]))
	return asset


## Returns [{"type": String, "data": PackedByteArray, "crc": int}] after checking the header.
func _read_chunks(bytes: PackedByteArray) -> Array[Dictionary]:
	var chunks: Array[Dictionary] = []
	assert_eq(bytes.slice(0, 4).get_string_from_ascii(), "GOX ")
	assert_eq(bytes.decode_s32(4), 2)
	var offset := 8
	while offset < bytes.size():
		var length := bytes.decode_s32(offset + 4)
		(
			chunks
			. append(
				{
					"type": bytes.slice(offset, offset + 4).get_string_from_ascii(),
					"data": bytes.slice(offset + 8, offset + 8 + length),
					"crc": bytes.decode_s32(offset + 8 + length),
				}
			)
		)
		offset += 12 + length
	assert_eq(offset, bytes.size(), "chunk lengths add up to the file size")
	return chunks


func _export(voxels: Dictionary) -> Array[Dictionary]:
	assert_eq(GoxWriter.save_file(_asset(voxels), PATH), OK)
	return _read_chunks(FileAccess.get_file_as_bytes(PATH))


## [{"index", "position": Vector3i}] from a LAYR chunk.
func _layer_blocks(data: PackedByteArray) -> Array[Dictionary]:
	var blocks: Array[Dictionary] = []
	for block in data.decode_s32(0):
		var at := 4 + block * 20
		(
			blocks
			. append(
				{
					"index": data.decode_s32(at),
					"position":
					Vector3i(
						data.decode_s32(at + 4), data.decode_s32(at + 8), data.decode_s32(at + 12)
					),
				}
			)
		)
	return blocks


func test_header_and_chunk_order() -> void:
	var chunks := _export({Vector3i(0, 0, 0): &"brick", Vector3i(20, 0, 0): &"moss"})
	var types: Array = chunks.map(func(chunk: Dictionary) -> String: return chunk.type)
	assert_eq(types, ["BL16", "BL16", "LAYR"])
	for chunk in chunks:
		assert_eq(chunk.crc, 0)


func test_block_png_maps_voxels() -> void:
	var chunks := _export({Vector3i(1, 2, 3): &"brick"})
	var image := Image.new()
	assert_eq(image.load_png_from_buffer(chunks[0].data), OK)
	assert_eq(image.get_size(), Vector2i(64, 64))
	image.convert(Image.FORMAT_RGBA8)
	var raw := image.get_data()
	# our (1, 2, 3) → Goxel cell (1, -4, 2) → block (0, -16, 0), inside (1, 12, 2)
	var at := 4 * (1 + 16 * 12 + 256 * 2)
	var brick := palette.get_def(palette.id_of(&"brick")).color
	assert_eq(Color8(raw[at], raw[at + 1], raw[at + 2], raw[at + 3]), Color(brick, 1.0))
	var solid := 0
	for pixel in 4096:
		solid += int(raw[pixel * 4 + 3] != 0)
	assert_eq(solid, 1)
	assert_eq(_layer_blocks(chunks[1].data)[0].position, Vector3i(0, -16, 0))


func test_negative_coordinates_align_to_blocks() -> void:
	var chunks := _export({Vector3i(-1, 0, 0): &"brick", Vector3i(16, 0, 0): &"brick"})
	var blocks := _layer_blocks(chunks[-1].data)
	assert_eq(blocks.size(), 2)
	assert_eq(blocks[0].position, Vector3i(-16, -16, 0))
	assert_eq(blocks[1].position, Vector3i(16, -16, 0))
	assert_eq(blocks.map(func(block: Dictionary) -> int: return block.index), [0, 1])


func test_hidden_voxels_are_not_exported() -> void:
	var chunks := _export({Vector3i(0, 0, 0): &"hidden"})
	assert_eq(chunks.size(), 1)
	assert_eq(chunks[0].data.decode_s32(0), 0)


func test_layer_dict_has_name_and_visible() -> void:
	var data: PackedByteArray = _export({Vector3i(0, 0, 0): &"brick"})[-1].data
	var at := 4 + 20
	var entries := {}
	while at < data.size():
		var key_length := data.decode_s32(at)
		var key := data.slice(at + 4, at + 4 + key_length).get_string_from_ascii()
		var value_length := data.decode_s32(at + 4 + key_length)
		entries[key] = data.slice(at + 8 + key_length, at + 8 + key_length + value_length)
		at += 8 + key_length + value_length
	assert_eq(at, data.size())
	assert_eq(entries["name"].get_string_from_utf8(), "sample")
	assert_eq(entries["visible"], PackedByteArray([1]))
