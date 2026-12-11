extends Node3D
## Shows one voxel asset on a small meadow plate in the world's lighting:
##   <GODOT> --path <PROJ> res://scenes/asset_preview/asset_preview.tscn -- --asset=<name>
##       [--screenshot=<png>] [--yaw=<deg>] [--pitch=<deg>]

const PLATE_HALF := 120
const VOXEL_SIZE := 0.05

@onready var _camera: OrbitCamera = $Camera


func _ready() -> void:
	var options := CliOptions.parse(OS.get_cmdline_user_args())
	var palette := DefaultPalette.build()
	var asset_name := StringName(options.get("asset", "pine_1"))
	var assets := AssetLibrary.load_folder(AssetLibrary.ASSET_FOLDER, palette)
	if not assets.has(asset_name):
		Log.error("no such asset: %s" % asset_name, "Preview")
		get_tree().quit(1)
		return
	_spawn_plate(palette)
	_spawn_asset(assets, asset_name)
	_aim_camera(assets[asset_name], options)
	if options.has("screenshot"):
		CliOptions.save_screenshot_and_quit.call_deferred(
			get_tree(), get_viewport(), options.screenshot
		)


func _spawn_plate(palette: VoxelPalette) -> void:
	var grid := VoxelGrid.new()
	var low := Vector3i(-PLATE_HALF, -2, -PLATE_HALF)
	var high := Vector3i(PLATE_HALF - 1, -1, PLATE_HALF - 1)
	grid.fill_box(low, high, palette.id_of(&"meadow_mid"))
	var material := DioramaGenerator.make_material(0.0)
	for key in grid.chunk_keys():
		var arrays := VoxelMesher.build_chunk_arrays(grid, palette, key, 1, VOXEL_SIZE)
		var instance := MeshInstance3D.new()
		instance.mesh = VoxelMesher.build_mesh(arrays, material, material)
		instance.position = Vector3(key * VoxelGrid.CHUNK_SIZE) * VOXEL_SIZE
		add_child(instance)


func _spawn_asset(assets: Dictionary[StringName, VoxelAsset], asset_name: StringName) -> void:
	var opaque := DioramaGenerator.make_material(0.0)
	var emissive := DioramaGenerator.make_material(DioramaGenerator.WINDOW_EMISSION)
	var meshes := AssetLibrary.load_meshes(assets, VOXEL_SIZE, opaque, emissive)
	for part: Dictionary in meshes.get(asset_name, []):
		var instance := MeshInstance3D.new()
		instance.mesh = part.mesh
		instance.position = part.offset
		add_child(instance)


func _aim_camera(asset: VoxelAsset, options: Dictionary) -> void:
	var size := asset.grid.bounds().size * VOXEL_SIZE
	_camera.target = Vector3(0.0, size.y * 0.45, 0.0)
	_camera.yaw_deg = float(options.get("yaw", 35.0))
	_camera.set_pitch(float(options.get("pitch", -20.0)))
	_camera.set_distance(maxf(size.y, maxf(size.x, size.z)) * 2.4)
