extends SceneTree
## Builds every asset from AssetCatalog and writes assets/voxel/<name>.vxa (loaded by the
## game) and assets/gox/<name>.gox (for viewing in Goxel). Run after editing a recipe:
##   <GODOT> --headless --path <PROJ> -s tools/assets/build_assets.gd [-- --only=<name>]

const VXA_FOLDER := "res://assets/voxel"
const GOX_FOLDER := "res://assets/gox"
const LOD_FOLDER := "res://assets/voxel/lod"


func _initialize() -> void:
	# An empty runtime fallback would overwrite the committed LOD assets.
	if not NativeExtension.has_native_method(VoxelDownsampler.NATIVE_CLASS, &"downsample_chunks"):
		VoxelLog.error(
			"Build voxel_native before rebuilding assets (see native/README.md)", "Assets"
		)
		quit(1)
		return
	var palette := DefaultPalette.build()
	DirAccess.make_dir_recursive_absolute(LOD_FOLDER)
	var only := _only_argument()
	for asset_name in AssetCatalog.names():
		if only.is_empty() or String(asset_name) == only:
			_build_one(asset_name, palette)
	quit()


func _only_argument() -> String:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--only="):
			return argument.trim_prefix("--only=")
	return ""


func _build_one(asset_name: StringName, palette: VoxelPalette) -> void:
	var start := Time.get_ticks_msec()
	var asset := AssetCatalog.build(asset_name, palette)
	# The shadow copy is cut from the solid asset: a hollowed one would come out with holes.
	var lod := VoxelDownsampler.downsample(asset)
	VoxelHollower.hollow(lod.grid, palette)
	VoxelHollower.hollow(asset.grid, palette)
	var lod_error := VoxelAssetFile.save_file(lod, LOD_FOLDER.path_join(asset_name + ".vxa"))
	var vxa_error := VoxelAssetFile.save_file(asset, VXA_FOLDER.path_join(asset_name + ".vxa"))
	var gox_error := GoxWriter.save_file(asset, GOX_FOLDER.path_join(asset_name + ".gox"))
	if vxa_error != OK or gox_error != OK or lod_error != OK:
		VoxelLog.error(
			(
				"%s: vxa %s, gox %s, lod %s"
				% [
					asset_name,
					error_string(vxa_error),
					error_string(gox_error),
					error_string(lod_error)
				]
			),
			"Assets"
		)
		return
	var size := Vector3i(asset.grid.bounds().size)
	var seconds := (Time.get_ticks_msec() - start) / 1000.0
	VoxelLog.info(
		(
			"%s: %d voxels (%d drawn), size %s, %.1f s"
			% [
				asset_name,
				asset.grid.voxel_count(),
				asset.grid.drawn_voxel_count(palette),
				size,
				seconds
			]
		),
		"Assets"
	)
