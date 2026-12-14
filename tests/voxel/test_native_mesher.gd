extends GutTest

const EXTENSION_PATH := "res://native/bin/voxel_native.gdextension"


func test_extension_loads() -> void:
	if not FileAccess.file_exists(EXTENSION_PATH) and not OS.has_environment("VOXEL_REQUIRE_NATIVE"):
		pending("Build voxel_native to exercise the native backend.")
		return
	assert_true(ClassDB.class_exists(&"VoxelMesherNative"), "The native mesher must register.")
