extends GutTest
## One place discovers the native library; these pin its answers so a stale or missing build
## reports absence instead of failing later.


func test_capability_false_for_missing_method() -> void:
	assert_false(NativeExtension.has_native_method(NativeExtension.MESHER_CLASS, &"no_such_method"))
	assert_false(NativeExtension.has_native_method(&"NoSuchNativeClass", &"build_arrays"))


func test_backend_id_matches_mesher() -> void:
	assert_eq(NativeExtension.backend_id(), VoxelMesher.backend_id())


func test_loaded_state_matches_backend_id() -> void:
	assert_eq(NativeExtension.is_loaded(), NativeExtension.backend_id() != "gdscript")
	if OS.has_environment("VOXEL_REQUIRE_NATIVE"):
		assert_true(NativeExtension.is_loaded(), "VOXEL_REQUIRE_NATIVE needs the library")


func test_without_library_everything_reports_absent() -> void:
	if NativeExtension.is_loaded():
		pending("the library is loaded here")
		return
	assert_false(NativeExtension.has_native_method(NativeExtension.MESHER_CLASS, &"build_arrays"))
	assert_false(VoxelMesher.is_native_enabled())
	assert_eq(VoxelMesher.effective_padding(true), &"script")
	assert_eq(VoxelMesher.backend_id(), "gdscript")


func test_loaded_library_reports_known_methods() -> void:
	if not NativeExtension.is_loaded():
		pending("no native library")
		return
	assert_true(NativeExtension.has_native_method(NativeExtension.MESHER_CLASS, &"build_arrays"))
