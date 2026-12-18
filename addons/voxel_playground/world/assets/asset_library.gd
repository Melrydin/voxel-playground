@tool
class_name AssetLibrary
## Loads the .vxa voxel assets and meshes every asset once, so the world can place many
## instances of it. Each asset becomes one mesh whose vertices are measured from its pivot;
## meshes are cached per asset, under <root>/<asset>/<key>/.

## The playground's own pack; hosts point asset_folders at their own folders instead.
const ASSET_FOLDER := "res://assets/voxel"
const CACHE_ROOT := "user://voxel_cache_asset_meshes"
## Half-resolution shadow copies of the assets, written by the build tool next to them.
const LOD_SUBFOLDER := "lod"
const LOD_FOLDER := ASSET_FOLDER + "/" + LOD_SUBFOLDER
## The copies are meshed per asset too, under a root of their own.
const LOD_CACHE_SUFFIX := "_lod"
const VOXEL_CODE_FOLDER := AddonPaths.VOXEL


static func load_folder(
	folder: String, palette: VoxelPalette
) -> Dictionary[StringName, VoxelAsset]:
	var assets: Dictionary[StringName, VoxelAsset] = {}
	for file in _asset_files(folder):
		var asset := VoxelAssetFile.load_file(folder.path_join(file), palette)
		if asset != null:
			assets[asset.name] = asset
	return assets


## Loads every pack and merges the dictionaries. A name collision between packs keeps the
## first pack's asset and warns: silently overwriting would hide a misnamed pack.
static func load_folders(
	folders: Array[String], palette: VoxelPalette
) -> Dictionary[StringName, VoxelAsset]:
	var merged: Dictionary[StringName, VoxelAsset] = {}
	for folder in folders:
		var assets := load_folder(folder, palette)
		for asset_name in assets:
			if merged.has(asset_name):
				VoxelLog.warn(
					(
						"asset %s in %s is shadowed by an earlier pack; first pack wins"
						% [asset_name, folder]
					),
					"Assets"
				)
				continue
			merged[asset_name] = assets[asset_name]
	return merged


## The lod subfolder of one pack, when the pack has one (it is optional).
static func lod_folder(folder: String) -> String:
	return folder.path_join(LOD_SUBFOLDER)


## Every pack's existing lod subfolder, in pack order; a missing one is not an error.
static func lod_folders(folders: Array[String]) -> Array[String]:
	var lods: Array[String] = []
	for folder in folders:
		var lod := lod_folder(folder)
		if DirAccess.dir_exists_absolute(lod):
			lods.append(lod)
	return lods


## The first pack's file for the asset name, or "" when no pack has it.
static func find_asset_file(folders: Array[String], asset_name: String) -> String:
	for folder in folders:
		var path := folder.path_join(asset_name + ".vxa")
		if FileAccess.file_exists(path):
			return path
	return ""


## Asset name → its mesh; assets that mesh to nothing are left out. Each asset has its own
## cache under cache_root/<name>/<key>, so a changed or unselected asset touches no other.
static func load_meshes(
	assets: Dictionary[StringName, VoxelAsset],
	voxel_size: float,
	opaque: Material,
	emissive: Material,
	folders: Array[String] = [ASSET_FOLDER],
	cache_root: String = CACHE_ROOT
) -> Dictionary[StringName, ArrayMesh]:
	var digest := code_digest()
	var caches: Dictionary[StringName, MeshCache] = {}
	for asset_name in assets:
		var key := asset_key(assets[asset_name], folders, voxel_size, digest)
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


## One asset's cache key: the voxel code, its file in whichever pack holds it, voxel size and
## its own palette.
static func asset_key(
	asset: VoxelAsset, folders: Array[String], voxel_size: float, code_digest: String
) -> String:
	var hashing := HashingContext.new()
	hashing.start(HashingContext.HASH_MD5)
	hashing.update(code_digest.to_utf8_buffer())
	var path := find_asset_file(folders, String(asset.name))
	if path.is_empty():
		VoxelLog.warn("no .vxa for asset %s in %s" % [asset.name, str(folders)], "Assets")
	else:
		hashing.update(FileAccess.get_file_as_bytes(path))
	hashing.update(var_to_bytes(voxel_size))
	hashing.update(palette_digest(asset.palette).to_utf8_buffer())
	return hashing.finish().hex_encode()


## Hash of everything the mesh build reads from the palette. Colours are excluded on purpose:
## the shaders look them up at runtime, so a recolour never rebuilds a mesh.
static func palette_digest(palette: VoxelPalette) -> String:
	var hashing := HashingContext.new()
	hashing.start(HashingContext.HASH_MD5)
	_hash_palette(hashing, palette)
	return hashing.finish().hex_encode()


## Backend and every script in voxel/, hashed once per load: all assets share it.
static func code_digest() -> String:
	var hashing := HashingContext.new()
	hashing.start(HashingContext.HASH_MD5)
	hashing.update(VoxelMesher.backend_id().to_utf8_buffer())
	for path in code_sources():
		hashing.update((load(path) as GDScript).source_code.to_utf8_buffer())
	return hashing.finish().hex_encode()


## Covers every pack's file contents, voxel code, voxel size, and the palette data needed to
## build the meshes. The shaders look up the palette colours at runtime.
static func cache_key(
	folders: Array[String], voxel_size: float, assets: Dictionary[StringName, VoxelAsset]
) -> String:
	var hashing := HashingContext.new()
	hashing.start(HashingContext.HASH_MD5)
	hashing.update(VoxelMesher.backend_id().to_utf8_buffer())
	for folder in folders:
		for file in _asset_files(folder):
			hashing.update(file.to_utf8_buffer())
			hashing.update(FileAccess.get_file_as_bytes(folder.path_join(file)))
	for path in code_sources():
		hashing.update((load(path) as GDScript).source_code.to_utf8_buffer())
	hashing.update(var_to_bytes(voxel_size))
	for asset_name in assets:
		hashing.update(palette_digest(assets[asset_name].palette).to_utf8_buffer())
	return hashing.finish().hex_encode()


## Every script in voxel/: the mesher spreads over several files (greedy merging, tables).
static func code_sources() -> PackedStringArray:
	return MeshCache.collect_scripts(VOXEL_CODE_FOLDER)


static func _hash_palette(hashing: HashingContext, palette: VoxelPalette) -> void:
	hashing.update(var_to_bytes(palette.color_ids))
	for definition in palette.materials:
		var values := [
			definition.name,
			definition.variation,
			definition.emissive,
			definition.hidden,
			definition.liquid
		]
		hashing.update(var_to_bytes(values))


static func _asset_files(folder: String) -> PackedStringArray:
	var files := PackedStringArray()
	if not DirAccess.dir_exists_absolute(folder):
		VoxelLog.warn("asset folder missing: %s" % folder, "Assets")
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
