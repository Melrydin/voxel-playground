@tool
class_name AssetLibrary
## Loads the .vxa voxel assets and meshes every asset once, so the world can place many
## instances of it. Each asset becomes one mesh per 32³ chunk with the chunk's offset from
## the pivot; meshes are cached per content of the asset folder.

const ASSET_FOLDER := "res://assets/voxel"
const CACHE_ROOT := "user://voxel_cache_assets"
const NAME_SEPARATOR := "__"
## Half-resolution shadow copies of the assets, written by the build tool next to them.
const LOD_SUBFOLDER := "lod"
const LOD_FOLDER := ASSET_FOLDER + "/" + LOD_SUBFOLDER
## MeshCache keeps one key per root, so the copies need a root of their own.
const LOD_CACHE_SUFFIX := "_lod"


static func load_folder(
	folder: String, palette: VoxelPalette
) -> Dictionary[StringName, VoxelAsset]:
	var assets: Dictionary[StringName, VoxelAsset] = {}
	for file in _asset_files(folder):
		var asset := VoxelAssetFile.load_file(folder.path_join(file), palette)
		if asset != null:
			assets[asset.name] = asset
	return assets


## Asset name → Array of {"offset": Vector3, "mesh": ArrayMesh}.
static func load_meshes(
	assets: Dictionary[StringName, VoxelAsset],
	voxel_size: float,
	opaque: Material,
	emissive: Material,
	folder: String = ASSET_FOLDER,
	cache_root: String = CACHE_ROOT
) -> Dictionary[StringName, Array]:
	var cache := MeshCache.new(cache_key(folder, voxel_size, assets), cache_root)
	var named: Dictionary[String, ArrayMesh] = {}
	if cache.has_all():
		named = cache.load_all()
	if named.is_empty():
		named = _build_meshes(assets, voxel_size)
		cache.save_all(named)
	for mesh: ArrayMesh in named.values():
		_apply_materials(mesh, opaque, emissive)
	return _parts_by_asset(assets, named, voxel_size)


## Covers file contents, mesher code, voxel size and palette colours: all four end up in the
## baked vertex colours or positions.
static func cache_key(
	folder: String, voxel_size: float, assets: Dictionary[StringName, VoxelAsset]
) -> String:
	var hashing := HashingContext.new()
	hashing.start(HashingContext.HASH_MD5)
	for file in _asset_files(folder):
		hashing.update(file.to_utf8_buffer())
		hashing.update(FileAccess.get_file_as_bytes(folder.path_join(file)))
	hashing.update((load("res://voxel/voxel_mesher.gd") as GDScript).source_code.to_utf8_buffer())
	hashing.update(var_to_bytes(voxel_size))
	for asset_name in assets:
		_hash_palette(hashing, assets[asset_name].palette)
	return hashing.finish().hex_encode()


static func _hash_palette(hashing: HashingContext, palette: VoxelPalette) -> void:
	for definition in palette.materials:
		var values := [
			definition.name, definition.color, definition.variation, definition.emission_energy
		]
		hashing.update(var_to_bytes(values + [definition.hidden]))


static func _asset_files(folder: String) -> PackedStringArray:
	var files := PackedStringArray()
	if not DirAccess.dir_exists_absolute(folder):
		Log.warn("asset folder missing: %s" % folder, "Assets")
		return files
	for file in DirAccess.get_files_at(folder):
		if file.get_extension() == "vxa":
			files.append(file)
	files.sort()
	return files


## Meshes every chunk of every asset on the worker pool; names are "<asset>__chunk_x_y_z".
static func _build_meshes(
	assets: Dictionary[StringName, VoxelAsset], voxel_size: float
) -> Dictionary[String, ArrayMesh]:
	var jobs: Array[Array] = []
	for asset: VoxelAsset in assets.values():
		for key in asset.grid.chunk_keys():
			jobs.append([asset, key])
	var results: Array[Dictionary] = []
	results.resize(jobs.size())
	var mesh_one := func(index: int) -> void:
		var asset: VoxelAsset = jobs[index][0]
		results[index] = VoxelMesher.build_chunk_arrays(
			asset.grid, asset.palette, jobs[index][1], 0, voxel_size
		)
	var task := WorkerThreadPool.add_group_task(mesh_one, jobs.size())
	WorkerThreadPool.wait_for_group_task_completion(task)
	var named: Dictionary[String, ArrayMesh] = {}
	for index in jobs.size():
		var mesh := VoxelMesher.build_mesh(results[index], null, null)
		if mesh != null:
			named[part_name(jobs[index][0].name, jobs[index][1])] = mesh
	return named


static func part_name(asset_name: StringName, key: Vector3i) -> String:
	return "%s%s%s" % [asset_name, NAME_SEPARATOR, MeshCache.chunk_name(key)]


static func _apply_materials(mesh: ArrayMesh, opaque: Material, emissive: Material) -> void:
	for surface in mesh.get_surface_count():
		var is_glow := mesh.surface_get_name(surface) == "emissive"
		mesh.surface_set_material(surface, emissive if is_glow else opaque)


static func _parts_by_asset(
	assets: Dictionary[StringName, VoxelAsset],
	named: Dictionary[String, ArrayMesh],
	voxel_size: float
) -> Dictionary[StringName, Array]:
	var parts: Dictionary[StringName, Array] = {}
	for part in named:
		var split := part.split(NAME_SEPARATOR)
		var asset_name := StringName(split[0])
		if not assets.has(asset_name):
			continue
		var key := MeshCache.key_from_name(split[1])
		var offset := Vector3(key * VoxelGrid.CHUNK_SIZE - assets[asset_name].pivot) * voxel_size
		if not parts.has(asset_name):
			parts[asset_name] = []
		parts[asset_name].append({"offset": offset, "mesh": named[part]})
	return parts
