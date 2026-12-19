extends Node3D
## Shows one voxel asset on a small meadow plate in the world's lighting:
##   <GODOT> --path <PROJ> res://demo/scenes/asset_preview/asset_preview.tscn -- --asset=<name>
##       [--pack=<folder>] [--screenshot=<png>] [--yaw=<deg>] [--pitch=<deg>]

const PLATE_HALF := 120
const VOXEL_SIZE := 0.05

@onready var _camera: OrbitCamera = $Camera


func _ready() -> void:
	var options := CliOptions.parse(OS.get_cmdline_user_args())
	var palette := DefaultPalette.build()
	WorldMaterials.apply_palette(palette)
	var asset_name := String(options.get("asset", "pine_1"))
	var pack := String(options.get("pack", PlaygroundParams.ASSET_FOLDER))
	var asset := _load_asset(pack, asset_name, palette)
	if asset == null:
		VoxelLog.error("no such asset: %s" % asset_name, "Preview")
		get_tree().quit(1)
		return
	_spawn_plate(palette)
	_spawn_asset(asset)
	_aim_camera(asset, options)
	if options.has("screenshot"):
		CliOptions.save_screenshot_and_quit.call_deferred(
			get_tree(), get_viewport(), options.screenshot
		)


func _load_asset(pack: String, asset_name: String, palette: VoxelPalette) -> VoxelAsset:
	var path := pack.path_join(asset_name + ".vxa")
	if asset_name != asset_name.get_file() or not FileAccess.file_exists(path):
		return null
	return VoxelAssetFile.load_file(path, palette)


func _spawn_plate(palette: VoxelPalette) -> void:
	var grid := VoxelGrid.new()
	var low := Vector3i(-PLATE_HALF, -2, -PLATE_HALF)
	var high := Vector3i(PLATE_HALF - 1, -1, PLATE_HALF - 1)
	grid.fill_box(low, high, palette.id_of(&"meadow_mid"))
	var material := WorldMaterials.make_material(0.0, VOXEL_SIZE)
	for key in grid.chunk_keys():
		var arrays := VoxelMesher.build_chunk_arrays(grid, palette, key, VOXEL_SIZE)
		var instance := MeshInstance3D.new()
		instance.mesh = VoxelMeshArrays.build_mesh(arrays, material, material)
		instance.position = Vector3(key * VoxelGrid.CHUNK_SIZE) * VOXEL_SIZE
		add_child(instance)


func _spawn_asset(asset: VoxelAsset) -> void:
	var opaque := WorldMaterials.make_material(0.0, VOXEL_SIZE)
	var emissive := WorldMaterials.make_material(WorldMaterials.WINDOW_EMISSION, VOXEL_SIZE)
	var assets: Dictionary[StringName, VoxelAsset] = {asset.name: asset}
	var meshes := AssetLibrary.load_meshes(assets, VOXEL_SIZE, opaque, emissive)
	var instance := MeshInstance3D.new()
	instance.mesh = meshes.get(asset.name)
	add_child(instance)


func _aim_camera(asset: VoxelAsset, options: Dictionary) -> void:
	var size := asset.grid.bounds().size * VOXEL_SIZE
	_camera.target = Vector3(0.0, size.y * 0.45, 0.0)
	_camera.yaw_deg = float(options.get("yaw", 35.0))
	_camera.set_pitch(float(options.get("pitch", -20.0)))
	_camera.set_distance(maxf(size.y, maxf(size.x, size.z)) * 2.4)
