extends GutTest
## The .vxa files live in git and outlive palette edits, so loading must survive reordering
## and reject broken files without crashing the world build.

const FOLDER := "user://test_assets"

var palette: VoxelPalette


func before_each() -> void:
	palette = DefaultPalette.build()
	DirAccess.make_dir_recursive_absolute(FOLDER)


func after_all() -> void:
	for file in DirAccess.get_files_at(FOLDER):
		DirAccess.remove_absolute(FOLDER.path_join(file))
	DirAccess.remove_absolute(FOLDER)


func _sample_asset() -> VoxelAsset:
	var asset := VoxelAsset.new()
	asset.grid = VoxelGrid.new()
	asset.grid.set_voxel(Vector3i(0, 0, 0), palette.id_of(&"brick"))
	asset.grid.set_voxel(Vector3i(-1, 3, 2), palette.id_of(&"moss"))
	asset.grid.fill_box(Vector3i(30, 0, 0), Vector3i(34, 2, 1), palette.id_of(&"window_glow"))
	asset.pivot = Vector3i(4, 0, -2)
	asset.palette = palette
	return asset


func _assert_same_voxels(
	expected: VoxelGrid,
	expected_palette: VoxelPalette,
	actual: VoxelGrid,
	actual_palette: VoxelPalette
) -> void:
	assert_eq(actual.voxel_count(), expected.voxel_count())
	for key in expected.chunk_keys():
		var data := expected.get_chunk(key)
		for index in data.size():
			if data[index] == 0:
				continue
			var position := (
				key * VoxelGrid.CHUNK_SIZE + Vector3i(index % 32, (index / 32) % 32, index / 1024)
			)
			var id := actual.get_voxel(position)
			assert_gt(id, 0, str(position))
			if id > 0:
				assert_eq(
					actual_palette.get_def(id).name, expected_palette.get_def(data[index]).name
				)


func test_roundtrip_keeps_voxels_and_pivot() -> void:
	var asset := _sample_asset()
	var path := FOLDER.path_join("a.vxa")
	assert_eq(VoxelAssetFile.save_file(asset, path), OK)
	var loaded := VoxelAssetFile.load_file(path, palette)
	assert_not_null(loaded)
	if loaded == null:
		return
	assert_eq(loaded.name, &"a")
	assert_eq(loaded.pivot, asset.pivot)
	_assert_same_voxels(asset.grid, palette, loaded.grid, loaded.palette)


func test_palette_reorder_keeps_materials() -> void:
	var path := FOLDER.path_join("reorder.vxa")
	VoxelAssetFile.save_file(_sample_asset(), path)
	var reversed := VoxelPalette.new()
	for index in range(palette.materials.size() - 1, -1, -1):
		reversed.add(palette.materials[index])
	var loaded := VoxelAssetFile.load_file(path, reversed)
	assert_not_null(loaded)
	if loaded != null:
		_assert_same_voxels(_sample_asset().grid, palette, loaded.grid, loaded.palette)
		assert_same(loaded.palette.get_def(1), palette.get_def(palette.id_of(&"brick")))


func test_unknown_material_fails() -> void:
	var path := FOLDER.path_join("unknown.vxa")
	VoxelAssetFile.save_file(_sample_asset(), path)
	var small := VoxelPalette.new()
	small.add(palette.get_def(palette.id_of(&"brick")))
	assert_null(VoxelAssetFile.load_file(path, small))
	assert_push_error("unknown voxel material")
	assert_push_error("damaged")


func test_truncated_file_fails_cleanly() -> void:
	var path := FOLDER.path_join("cut.vxa")
	VoxelAssetFile.save_file(_sample_asset(), path)
	var bytes := FileAccess.get_file_as_bytes(path)
	var cut := FileAccess.open(path, FileAccess.WRITE)
	cut.store_buffer(bytes.slice(0, bytes.size() / 2))
	cut.close()
	assert_null(VoxelAssetFile.load_file(path, palette))
	var wrong := FileAccess.open(path, FileAccess.WRITE)
	wrong.store_buffer("XXXX".to_utf8_buffer() + bytes.slice(4))
	wrong.close()
	assert_null(VoxelAssetFile.load_file(path, palette))
	assert_null(VoxelAssetFile.load_file(FOLDER.path_join("missing.vxa"), palette))
	assert_push_error_count(3)


func test_file_is_compressed() -> void:
	var asset := VoxelAsset.new()
	asset.grid = VoxelGrid.new()
	asset.palette = palette
	asset.grid.fill_box(Vector3i.ZERO, Vector3i(31, 31, 31), palette.id_of(&"brick"))
	var path := FOLDER.path_join("full.vxa")
	VoxelAssetFile.save_file(asset, path)
	assert_lt(FileAccess.get_file_as_bytes(path).size(), 2000)


## Bounds come from the header: scanning every voxel of every asset cost 1.5 s per start.
func test_loaded_bounds_come_from_the_header() -> void:
	var asset := _sample_asset()
	var path := FOLDER.path_join("bounds.vxa")
	VoxelAssetFile.save_file(asset, path)
	var loaded := VoxelAssetFile.load_file(path, palette)
	assert_eq(loaded.bounds(), asset.grid.bounds())
	for key in loaded.grid.chunk_keys():
		loaded.grid.erase_chunk(key)
	assert_eq(loaded.bounds(), asset.grid.bounds(), "taken from the header, not rescanned")


func test_built_asset_bounds_follow_the_grid() -> void:
	assert_eq(_sample_asset().bounds(), _sample_asset().grid.bounds())


## The shaders look colours up by the world palette's id; a loaded asset keeps file-local ids,
## so its palette must say which world column each local id reads.
func test_loaded_palette_maps_local_ids_to_world_columns() -> void:
	var path := FOLDER.path_join("columns.vxa")
	VoxelAssetFile.save_file(_sample_asset(), path)
	var loaded := VoxelAssetFile.load_file(path, palette)
	assert_not_null(loaded)
	if loaded == null:
		return
	for local_id in range(1, loaded.palette.materials.size() + 1):
		var material_name := loaded.palette.get_def(local_id).name
		assert_eq(loaded.palette.color_id_of(local_id), palette.id_of(material_name), material_name)
