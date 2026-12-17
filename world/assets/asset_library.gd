@tool
class_name AssetLibrary
## Loads the .vxa voxel assets and meshes every asset once, so the world can place many
## instances of it. Each asset becomes one mesh whose vertices are measured from its pivot;
## meshes are cached per asset, under <root>/<asset>/<key>/.

const ASSET_FOLDER := "res://assets/voxel"
const CACHE_ROOT := "user://voxel_cache_asset_meshes"
## Half-resolution shadow copies of the assets, written by the build tool next to them.
const LOD_SUBFOLDER := "lod"
const LOD_FOLDER := ASSET_FOLDER + "/" + LOD_SUBFOLDER
## The copies are meshed per asset too, under a root of their own.
const LOD_CACHE_SUFFIX := "_lod"
const VOXEL_CODE_FOLDER := "res://voxel"

static var cache_key_calls: int = 0


static func load_folder(
	folder: String, palette: VoxelPalette
) -> Dictionary[StringName, VoxelAsset]:
	var assets: Dictionary[StringName, VoxelAsset] = {}
	for file in _asset_files(folder):
		var asset := VoxelAssetFile.load_file(folder.path_join(file), palette)
		if asset != null:
			assets[asset.name] = asset
	return assets


## Asset name → its mesh; assets that mesh to nothing are left out. Each asset has its own
## cache under cache_root/<name>/<key>, so a changed or unselected asset touches no other.
static func load_meshes(
	assets: Dictionary[StringName, VoxelAsset],
	voxel_size: float,
	opaque: Material,
	emissive: Material,
	folder: String = ASSET_FOLDER,
	cache_root: String = CACHE_ROOT
) -> Dictionary[StringName, ArrayMesh]:
	var digest := code_digest()
	var caches: Dictionary[StringName, MeshCache] = {}
	for asset_name in assets:
		var key := asset_key(assets[asset_name], folder, voxel_size, digest)
		caches[asset_name] = MeshCache.new(key, cache_root.path_join(asset_name))
	var named := _load_cached(caches)
	named.merge(_build_missing(assets, caches, named, voxel_size))
	var meshes: Dictionary[StringName, ArrayMesh] = {}
	for asset_name in named:
		apply_materials(named[asset_name], opaque, emissive)
		meshes[StringName(asset_name)] = named[asset_name]
	return meshes


static func _load_cached(
	caches: Dictionary[StringName, MeshCache]
) -> Dictionary[String, ArrayMesh]:
	var named: Dictionary[String, ArrayMesh] = {}
	for asset_name in caches:
		if caches[asset_name].has_all():
			named.merge(caches[asset_name].load_all())
	return named


## Builds every asset without a usable cache in one pass, so the worker pool stays busy.
static func _build_missing(
	assets: Dictionary[StringName, VoxelAsset],
	caches: Dictionary[StringName, MeshCache],
	cached: Dictionary[String, ArrayMesh],
	voxel_size: float
) -> Dictionary[String, ArrayMesh]:
	var missing: Dictionary[StringName, VoxelAsset] = {}
	for asset_name in assets:
		if not cached.has(String(asset_name)):
			missing[asset_name] = assets[asset_name]
	if missing.is_empty():
		return {} as Dictionary[String, ArrayMesh]
	var built := _build_meshes(missing, voxel_size)
	for asset_name in built:
		caches[StringName(asset_name)].save_all({asset_name: built[asset_name]})
	return built


## One asset's cache key: the voxel code, its file, voxel size and its own palette.
static func asset_key(
	asset: VoxelAsset, folder: String, voxel_size: float, code_digest: String
) -> String:
	var hashing := HashingContext.new()
	hashing.start(HashingContext.HASH_MD5)
	hashing.update(code_digest.to_utf8_buffer())
	var path := folder.path_join(String(asset.name) + ".vxa")
	hashing.update(FileAccess.get_file_as_bytes(path))
	hashing.update(var_to_bytes(voxel_size))
	_hash_palette(hashing, asset.palette)
	return hashing.finish().hex_encode()


## Backend and every script in voxel/, hashed once per load: all assets share it.
static func code_digest() -> String:
	var hashing := HashingContext.new()
	hashing.start(HashingContext.HASH_MD5)
	hashing.update(VoxelMesher.backend_id().to_utf8_buffer())
	for path in code_sources():
		hashing.update((load(path) as GDScript).source_code.to_utf8_buffer())
	return hashing.finish().hex_encode()


## Covers file contents, the voxel code, voxel size and the palette's names, variations and
## colour columns: all of them end up in the mesh. Colours do not; the shaders look them up.
static func cache_key(
	folder: String, voxel_size: float, assets: Dictionary[StringName, VoxelAsset]
) -> String:
	cache_key_calls += 1
	var hashing := HashingContext.new()
	hashing.start(HashingContext.HASH_MD5)
	hashing.update(VoxelMesher.backend_id().to_utf8_buffer())
	for file in _asset_files(folder):
		hashing.update(file.to_utf8_buffer())
		hashing.update(FileAccess.get_file_as_bytes(folder.path_join(file)))
	for path in code_sources():
		hashing.update((load(path) as GDScript).source_code.to_utf8_buffer())
	hashing.update(var_to_bytes(voxel_size))
	for asset_name in assets:
		_hash_palette(hashing, assets[asset_name].palette)
	return hashing.finish().hex_encode()


## Every script in voxel/: the mesher spreads over several files (greedy merging, tables).
static func code_sources() -> PackedStringArray:
	return MeshCache.collect_scripts(VOXEL_CODE_FOLDER)


static func _hash_palette(hashing: HashingContext, palette: VoxelPalette) -> void:
	hashing.update(var_to_bytes(palette.color_ids))
	for definition in palette.materials:
		var values := [
			definition.name, definition.variation, definition.emission_energy, definition.hidden
		]
		hashing.update(var_to_bytes(values + [definition.liquid]))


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


## Meshes every chunk of every asset on the worker pool, then joins each asset's chunks.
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
			asset.grid, asset.palette, jobs[index][1], voxel_size
		)
	var task := WorkerThreadPool.add_group_task(mesh_one, jobs.size())
	WorkerThreadPool.wait_for_group_task_completion(task)
	return _join_by_asset(jobs, results, voxel_size)


static func _join_by_asset(
	jobs: Array[Array], results: Array[Dictionary], voxel_size: float
) -> Dictionary[String, ArrayMesh]:
	var parts: Dictionary[String, Array] = {}
	var offsets: Dictionary[String, PackedVector3Array] = {}
	for index in jobs.size():
		var asset: VoxelAsset = jobs[index][0]
		var key: Vector3i = jobs[index][1]
		if not parts.has(asset.name):
			parts[asset.name] = [] as Array[Dictionary]
			offsets[asset.name] = PackedVector3Array()
		parts[asset.name].append(results[index])
		offsets[asset.name].append(Vector3(key * VoxelGrid.CHUNK_SIZE - asset.pivot) * voxel_size)
	var named: Dictionary[String, ArrayMesh] = {}
	for asset_name in parts:
		var merged := VoxelMeshArrays.merge_arrays(parts[asset_name], offsets[asset_name])
		var mesh := VoxelMeshArrays.build_mesh(merged, null, null)
		if mesh != null:
			named[asset_name] = mesh
	return named


static func apply_materials(mesh: ArrayMesh, opaque: Material, emissive: Material) -> void:
	for surface in mesh.get_surface_count():
		var is_glow := mesh.surface_get_name(surface) == "emissive"
		mesh.surface_set_material(surface, emissive if is_glow else opaque)
