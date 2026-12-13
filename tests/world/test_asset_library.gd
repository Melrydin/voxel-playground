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


## One mesh per asset, spanning chunks, with its vertices measured from the pivot.
func test_mesh_is_relative_to_pivot() -> void:
	_write("two", [Vector3i(1, 0, 1), Vector3i(40, 0, 1)], Vector3i(16, 0, 16))
	var assets := AssetLibrary.load_folder(FOLDER, palette)
	var meshes := AssetLibrary.load_meshes(assets, 0.05, null, null, FOLDER, CACHE)
	var mesh: ArrayMesh = meshes[&"two"]
	var bounds := mesh.get_aabb()
	assert_true(bounds.position.is_equal_approx(Vector3(-0.75, 0, -0.75)), str(bounds))
	assert_true(bounds.end.is_equal_approx(Vector3(1.25, 0.05, -0.7)), str(bounds))
	assert_eq(mesh.surface_get_array_index_len(0) / 6, 12, "two cubes, six faces each")


func test_cache_roundtrip_and_key_changes_with_file() -> void:
	_write("a", [Vector3i.ZERO], Vector3i.ZERO)
	var assets := AssetLibrary.load_folder(FOLDER, palette)
	var key := AssetLibrary.cache_key(FOLDER, 0.05, assets)
	AssetLibrary.load_meshes(assets, 0.05, null, null, FOLDER, CACHE)
	assert_true(MeshCache.new(key, CACHE).has_all())
	var cached := AssetLibrary.load_meshes(assets, 0.05, null, null, FOLDER, CACHE)
	assert_true(cached[&"a"] is ArrayMesh)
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
			AssetLibrary.load_meshes(assets, 0.05, opaque, null, FOLDER, CACHE)[&"a"]
		)
		assert_same(mesh.surface_get_material(0), opaque)


func test_missing_folder_gives_no_assets() -> void:
	assert_eq(AssetLibrary.load_folder("user://no_such_asset_folder", palette).size(), 0)


## Colours come from the season palette in the shader, so a colour edit keeps the meshes;
## the variation still sits in UV.x and must miss the cache.
func test_cache_key_ignores_palette_colours_but_not_variation() -> void:
	_write("a", [Vector3i.ZERO], Vector3i.ZERO)
	var before := AssetLibrary.cache_key(FOLDER, 0.05, AssetLibrary.load_folder(FOLDER, palette))
	var recoloured := DefaultPalette.build()
	recoloured.get_def(recoloured.id_of(&"brick")).color = Color.WHITE
	var assets := AssetLibrary.load_folder(FOLDER, recoloured)
	assert_eq(AssetLibrary.cache_key(FOLDER, 0.05, assets), before)
	var jittered := DefaultPalette.build()
	jittered.get_def(jittered.id_of(&"brick")).variation = 0.5
	assets = AssetLibrary.load_folder(FOLDER, jittered)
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


## The mesher spans several scripts (greedy face merging lives in its own file); a change to
## any of them must rebuild the cached asset meshes.
func test_cache_key_covers_every_voxel_script() -> void:
	var expected := PackedStringArray()
	for folder in ["data", "formats", "materials", "meshing", "shaders"]:
		var path := "res://voxel".path_join(folder)
		for file in DirAccess.get_files_at(path):
			if file.ends_with(".gd"):
				expected.append(path.path_join(file))
	assert_gt(expected.size(), 0)
	var sources := AssetLibrary.code_sources()
	sources.sort()
	expected.sort()
	assert_eq(sources, expected)
