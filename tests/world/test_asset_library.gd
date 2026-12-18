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
	var key := _key_of(assets[&"a"], 0.05)
	AssetLibrary.load_meshes(assets, 0.05, null, null, FOLDER, CACHE)
	assert_true(MeshCache.new(key, CACHE.path_join("a")).has_all())
	var cached := AssetLibrary.load_meshes(assets, 0.05, null, null, FOLDER, CACHE)
	assert_true(cached[&"a"] is ArrayMesh)
	_write("a", [Vector3i.ZERO, Vector3i.ONE], Vector3i.ZERO)
	assert_ne(_key_of(assets[&"a"], 0.05), key)
	assert_ne(_key_of(assets[&"a"], 0.1), _key_of(assets[&"a"], 0.05))


func _key_of(asset: VoxelAsset, voxel_size: float) -> String:
	return AssetLibrary.asset_key(asset, FOLDER, voxel_size, AssetLibrary.code_digest())


func _mesh_path(asset_name: String, asset: VoxelAsset) -> String:
	return CACHE.path_join(asset_name).path_join(_key_of(asset, 0.05)).path_join(
		asset_name + ".res"
	)


## The preview and the overworld load different selections; neither may throw the other's cache away.
func test_smaller_selection_keeps_other_assets_cached() -> void:
	_write("a", [Vector3i.ZERO], Vector3i.ZERO)
	_write("b", [Vector3i.ONE], Vector3i.ZERO)
	var assets := AssetLibrary.load_folder(FOLDER, palette)
	AssetLibrary.load_meshes(assets, 0.05, null, null, FOLDER, CACHE)
	var b_path := _mesh_path("b", assets[&"b"])
	assert_true(FileAccess.file_exists(b_path), b_path)
	var b_time := FileAccess.get_modified_time(b_path)
	var only_a: Dictionary[StringName, VoxelAsset] = {&"a": assets[&"a"]}
	# Godot's mtime ticks in whole seconds: a rebuild after this wait must show a later time.
	OS.delay_msec(1100)
	AssetLibrary.load_meshes(only_a, 0.05, null, null, FOLDER, CACHE)
	AssetLibrary.load_meshes(assets, 0.05, null, null, FOLDER, CACHE)
	assert_true(DirAccess.dir_exists_absolute(CACHE.path_join("b")))
	assert_eq(FileAccess.get_modified_time(b_path), b_time)
	assert_gt(FileAccess.get_modified_time(_mesh_path("a", assets[&"a"])), 0)


func test_changed_asset_rebuilds_only_itself() -> void:
	_write("a", [Vector3i.ZERO], Vector3i.ZERO)
	_write("b", [Vector3i.ONE], Vector3i.ZERO)
	var assets := AssetLibrary.load_folder(FOLDER, palette)
	AssetLibrary.load_meshes(assets, 0.05, null, null, FOLDER, CACHE)
	var a_key_before := _key_of(assets[&"a"], 0.05)
	var b_path := _mesh_path("b", assets[&"b"])
	assert_true(FileAccess.file_exists(b_path))
	var b_time := FileAccess.get_modified_time(b_path)
	OS.delay_msec(1100)
	_write("a", [Vector3i.ZERO, Vector3i.ONE], Vector3i.ZERO)
	AssetLibrary.load_meshes(assets, 0.05, null, null, FOLDER, CACHE)
	var a_key_after := _key_of(assets[&"a"], 0.05)
	assert_ne(a_key_after, a_key_before)
	assert_true(FileAccess.file_exists(_mesh_path("a", assets[&"a"])))
	assert_eq_deep(
		DirAccess.get_directories_at(CACHE.path_join("a")), PackedStringArray([a_key_after])
	)
	assert_eq(FileAccess.get_modified_time(b_path), b_time)


func test_code_change_changes_every_asset_key() -> void:
	_write("a", [Vector3i.ZERO], Vector3i.ZERO)
	var a: VoxelAsset = AssetLibrary.load_folder(FOLDER, palette)[&"a"]
	assert_ne(
		AssetLibrary.asset_key(a, FOLDER, 0.05, "x"), AssetLibrary.asset_key(a, FOLDER, 0.05, "y")
	)


func test_emissive_toggle_changes_asset_key() -> void:
	_write("a", [Vector3i.ZERO], Vector3i.ZERO)
	var asset: VoxelAsset = AssetLibrary.load_folder(FOLDER, palette)[&"a"]
	var digest := AssetLibrary.code_digest()
	var before := AssetLibrary.asset_key(asset, FOLDER, 0.05, digest)
	var material := asset.palette.get_def(asset.palette.id_of(&"brick"))
	material.emissive = not material.emissive
	assert_ne(AssetLibrary.asset_key(asset, FOLDER, 0.05, digest), before)


## A crash between the .res and the manifest must not leave a folder has_all() accepts.
func test_folder_without_manifest_rebuilds() -> void:
	_write("a", [Vector3i.ZERO], Vector3i.ZERO)
	var assets := AssetLibrary.load_folder(FOLDER, palette)
	AssetLibrary.load_meshes(assets, 0.05, null, null, FOLDER, CACHE)
	var a_key := _key_of(assets[&"a"], 0.05)
	var a_cache := MeshCache.new(a_key, CACHE.path_join("a"))
	DirAccess.remove_absolute(CACHE.path_join("a").path_join(a_key).path_join(MeshCache.MANIFEST))
	assert_false(a_cache.has_all())
	var meshes := AssetLibrary.load_meshes(assets, 0.05, null, null, FOLDER, CACHE)
	assert_true(meshes[&"a"] is ArrayMesh)
	assert_true(a_cache.has_all())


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
	for folder in ["", "data", "formats", "materials", "meshing", "shaders"]:
		var path := AddonPaths.VOXEL.path_join(folder) if folder else AddonPaths.VOXEL
		for file in DirAccess.get_files_at(path):
			if file.ends_with(".gd"):
				expected.append(path.path_join(file))
	assert_gt(expected.size(), 0)
	var sources := AssetLibrary.code_sources()
	sources.sort()
	expected.sort()
	assert_eq(sources, expected)
