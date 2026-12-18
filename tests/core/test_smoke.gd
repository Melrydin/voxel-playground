extends GutTest
## Proves the headless test run, the class cache and the logger work at all.


func test_engine_version() -> void:
	assert_eq(Engine.get_version_info().major, 4)


func test_voxel_log_available() -> void:
	VoxelLog.info("smoke", "Test")
	assert_true(true)
