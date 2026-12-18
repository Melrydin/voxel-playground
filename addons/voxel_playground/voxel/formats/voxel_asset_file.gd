@tool
class_name VoxelAssetFile
## Reads and writes .vxa voxel assets: a small header, the used material names, then every
## 32³ chunk ZSTD-compressed. Materials are stored by name, so palette edits never break files;
## a loaded grid keeps the file's local ids and gets a matching palette instead of a remap.

const MAGIC := "VXA "
const VERSION := 1
const CHUNK_BYTES := VoxelGrid.CHUNK_VOLUME


static func save_file(asset: VoxelAsset, path: String) -> Error:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	var local_ids := _local_ids(asset.grid)
	file.store_buffer(MAGIC.to_ascii_buffer())
	file.store_32(VERSION)
	var bounds := asset.grid.bounds()
	_store_vector(file, Vector3i(bounds.position))
	_store_vector(file, Vector3i(bounds.size))
	_store_vector(file, asset.pivot)
	_store_materials(file, asset.palette, local_ids)
	_store_chunks(file, asset.grid, local_ids)
	file.close()
	return OK


## Returns null and logs when the file is missing, damaged or names an unknown material.
static func load_file(path: String, palette: VoxelPalette) -> VoxelAsset:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		VoxelLog.error("cannot open %s" % path, "VoxelAsset")
		return null
	var asset := _read_asset(file, palette)
	file.close()
	if asset == null:
		VoxelLog.error("damaged or incompatible asset: %s" % path, "VoxelAsset")
		return null
	asset.name = StringName(path.get_file().get_basename())
	asset.source_path = path
	return asset


## Maps palette ids to file-local ids 1..n in order of first use.
static func _local_ids(grid: VoxelGrid) -> Dictionary[int, int]:
	var local_ids: Dictionary[int, int] = {}
	for key in grid.chunk_keys():
		var data := grid.get_chunk(key)
		for id in range(1, VoxelPalette.MAX_MATERIALS + 1):
			if not local_ids.has(id) and data.has(id):
				local_ids[id] = local_ids.size() + 1
	return local_ids


static func _store_vector(file: FileAccess, value: Vector3i) -> void:
	file.store_32(value.x)
	file.store_32(value.y)
	file.store_32(value.z)


static func _store_materials(
	file: FileAccess, palette: VoxelPalette, local_ids: Dictionary[int, int]
) -> void:
	file.store_8(local_ids.size())
	for id: int in local_ids:
		var name_bytes := String(palette.get_def(id).name).to_utf8_buffer()
		file.store_8(name_bytes.size())
		file.store_buffer(name_bytes)


static func _store_chunks(
	file: FileAccess, grid: VoxelGrid, local_ids: Dictionary[int, int]
) -> void:
	var lookup := PackedByteArray()
	lookup.resize(VoxelPalette.MAX_MATERIALS + 1)
	for id: int in local_ids:
		lookup[id] = local_ids[id]
	var keys := grid.chunk_keys()
	file.store_32(keys.size())
	for key in keys:
		var data := grid.get_chunk(key)
		var local := PackedByteArray()
		local.resize(CHUNK_BYTES)
		for index in CHUNK_BYTES:
			local[index] = lookup[data[index]]
		var packed := local.compress(FileAccess.COMPRESSION_ZSTD)
		_store_vector(file, key)
		file.store_32(packed.size())
		file.store_buffer(packed)


static func _read_asset(file: FileAccess, palette: VoxelPalette) -> VoxelAsset:
	if file.get_length() < 48 or file.get_buffer(4).get_string_from_ascii() != MAGIC:
		return null
	if file.get_32() != VERSION:
		return null
	var asset := VoxelAsset.new()
	var low := _read_vector(file)
	asset.stored_bounds = AABB(Vector3(low), Vector3(_read_vector(file)))
	asset.has_stored_bounds = true
	asset.pivot = _read_vector(file)
	asset.palette = _read_materials(file, palette)
	if asset.palette == null or not _read_chunks(file, asset.grid):
		return null
	return asset


static func _read_vector(file: FileAccess) -> Vector3i:
	var x := _signed(file.get_32())
	var y := _signed(file.get_32())
	return Vector3i(x, y, _signed(file.get_32()))


static func _signed(value: int) -> int:
	return value - (1 << 32) if value >= (1 << 31) else value


## The asset's own palette in file order; null when a name is unknown or the list is cut off.
static func _read_materials(file: FileAccess, palette: VoxelPalette) -> VoxelPalette:
	var count := file.get_8()
	var local := VoxelPalette.new()
	local.color_ids.append(0)
	for index in count:
		var length := file.get_8()
		if _remaining(file) < length:
			return null
		var material_name := StringName(file.get_buffer(length).get_string_from_utf8())
		if not palette.has(material_name):
			VoxelLog.error("unknown voxel material in asset: %s" % material_name, "VoxelAsset")
			return null
		local.add(palette.get_def(palette.id_of(material_name)))
		local.color_ids.append(palette.id_of(material_name))
	return local


static func _read_chunks(file: FileAccess, grid: VoxelGrid) -> bool:
	if _remaining(file) < 4:
		return false
	var count := file.get_32()
	for index in count:
		if _remaining(file) < 16:
			return false
		var key := _read_vector(file)
		var length := file.get_32()
		if _remaining(file) < length:
			return false
		var local := file.get_buffer(length).decompress(CHUNK_BYTES, FileAccess.COMPRESSION_ZSTD)
		if local.size() != CHUNK_BYTES:
			return false
		grid.set_chunk(key, local)
	return true


static func _remaining(file: FileAccess) -> int:
	return file.get_length() - file.get_position()
