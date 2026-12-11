extends GutTest
## Assets are meshed once and placed many times, so their meshes must carry the pivot offset
## and survive a broken file next to them.

const FOLDER := "user://test_asset_lib"
const CACHE := "user://test_asset_lib_cache"

var palette: VoxelPalette


func before_each() -> void:
	palette = DefaultPalette.build()
	_clear(FOLDER)
	DirAccess.make_dir_recursive_absolute(FOLDER)
	MeshCache.clear_all(CACHE)


func after_all() -> void:
	_clear(FOLDER)
	MeshCache.clear_all(CACHE)


func _clear(folder: String) -> void:
	if not DirAccess.dir_exists_absolute(folder):
		return
	for file in DirAccess.get_files_at(folder):
		DirAccess.remove_absolute(folder.path_join(file))


func _write(asset_name: String, positions: Array[Vector3i], pivot: Vector3i) -> void:
	var asset := VoxelAsset.new()
	asset.palette = palette
	asset.pivot = pivot
	for position in positions:
		asset.grid.set_voxel(position, palette.id_of(&"brick"))
	VoxelAssetFile.save_file(asset, FOLDER.path_join(asset_name + ".vxa"))


func test_loads_every_vxa_in_folder() -> void:
	_write("a", [Vector3i.ZERO], Vector3i.ZERO)
	_write("b", [Vector3i.ONE], Vector3i.ZERO)
	var assets := AssetLibrary.load_folder(FOLDER, palette)
	assert_eq_deep(assets.keys(), [&"a", &"b"])
	assert_eq(assets[&"b"].grid.voxel_count(), 1)


func test_broken_file_is_skipped() -> void:
	_write("good", [Vector3i.ZERO], Vector3i.ZERO)
	var broken := FileAccess.open(FOLDER.path_join("broken.vxa"), FileAccess.WRITE)
	broken.store_buffer("XXXX not an asset".to_utf8_buffer())
	broken.close()
	var assets := AssetLibrary.load_folder(FOLDER, palette)
	assert_eq_deep(assets.keys(), [&"good"])
	assert_push_error("damaged")


func test_chunk_offsets_respect_pivot() -> void:
	_write("two", [Vector3i(1, 0, 1), Vector3i(40, 0, 1)], Vector3i(16, 0, 16))
	var assets := AssetLibrary.load_folder(FOLDER, palette)
	var meshes := AssetLibrary.load_meshes(assets, 0.05, null, null, FOLDER, CACHE)
	var offsets: Array = meshes[&"two"].map(func(part: Dictionary) -> Vector3: return part.offset)
	assert_eq(offsets.size(), 2)
	assert_true(
		offsets.any(
			func(offset: Vector3) -> bool: return offset.is_equal_approx(Vector3(-0.8, 0, -0.8))
		)
	)
	assert_true(
		offsets.any(
			func(offset: Vector3) -> bool: return offset.is_equal_approx(Vector3(0.8, 0, -0.8))
		)
	)
	for part: Dictionary in meshes[&"two"]:
		assert_true(part.mesh is ArrayMesh)


func test_cache_roundtrip_and_key_changes_with_file() -> void:
	_write("a", [Vector3i.ZERO], Vector3i.ZERO)
	var assets := AssetLibrary.load_folder(FOLDER, palette)
	var key := AssetLibrary.cache_key(FOLDER, 0.05, assets)
	AssetLibrary.load_meshes(assets, 0.05, null, null, FOLDER, CACHE)
	assert_true(MeshCache.new(key, CACHE).has_all())
	var cached := AssetLibrary.load_meshes(assets, 0.05, null, null, FOLDER, CACHE)
	assert_eq(cached[&"a"].size(), 1)
	_write("a", [Vector3i.ZERO, Vector3i.ONE], Vector3i.ZERO)
	assert_ne(AssetLibrary.cache_key(FOLDER, 0.05, assets), key)
	assert_ne(
		AssetLibrary.cache_key(FOLDER, 0.1, assets), AssetLibrary.cache_key(FOLDER, 0.05, assets)
	)


func test_materials_are_set_on_surfaces() -> void:
	_write("a", [Vector3i.ZERO], Vector3i.ZERO)
	var opaque := StandardMaterial3D.new()
	var assets := AssetLibrary.load_folder(FOLDER, palette)
	for attempt in 2:  # built, then from cache
		var mesh: ArrayMesh = (
			AssetLibrary.load_meshes(assets, 0.05, opaque, null, FOLDER, CACHE)[&"a"][0].mesh
		)
		assert_same(mesh.surface_get_material(0), opaque)


func test_missing_folder_gives_no_assets() -> void:
	assert_eq(AssetLibrary.load_folder("user://no_such_asset_folder", palette).size(), 0)


## Colours are baked into vertex colours, so a palette edit must miss the cache.
func test_cache_key_changes_with_palette_colours() -> void:
	_write("a", [Vector3i.ZERO], Vector3i.ZERO)
	var before := AssetLibrary.cache_key(FOLDER, 0.05, AssetLibrary.load_folder(FOLDER, palette))
	var recoloured := DefaultPalette.build()
	recoloured.get_def(recoloured.id_of(&"brick")).color = Color.WHITE
	var assets := AssetLibrary.load_folder(FOLDER, recoloured)
	assert_ne(AssetLibrary.cache_key(FOLDER, 0.05, assets), before)


## A renamed asset leaves its old file behind; the game would still load and mesh it.
func test_every_asset_file_is_in_the_catalog() -> void:
	var known := AssetCatalog.names()
	for file in DirAccess.get_files_at(AssetLibrary.ASSET_FOLDER):
		if file.get_extension() == "vxa":
			assert_has(known, StringName(file.get_basename()), file)


func test_every_lod_file_is_in_the_catalog() -> void:
	var known := AssetCatalog.names()
	var files := DirAccess.get_files_at(AssetLibrary.LOD_FOLDER)
	assert_eq(files.size(), known.size(), "one lod copy per asset")
	for file in files:
		assert_has(known, StringName(file.get_basename()), file)
