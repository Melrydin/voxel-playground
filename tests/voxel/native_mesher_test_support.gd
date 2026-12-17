extends RefCounted

const NATIVE_CLASS := &"VoxelMesherNative"
const VOXEL_SIZE := 0.05


static func require_native_build_arrays(test: GutTest) -> bool:
	if not VoxelMesher.has_native_binary() and not OS.has_environment("VOXEL_REQUIRE_NATIVE"):
		test.pending("Build voxel_native to exercise the native backend.")
		return false
	var available := ClassDB.class_has_method(NATIVE_CLASS, &"build_arrays")
	test.assert_true(available, "The native extension must expose build_arrays.")
	return available


static func make_random_grid(
	palette: VoxelPalette, random: RandomNumberGenerator, sample: int
) -> VoxelGrid:
	var grid := VoxelGrid.new()
	var count := palette.materials.size()
	for id in range(1, count + 1):
		grid.set_voxel(VoxelGrid.position_of_index(id * 19), id)
	for index in 300 + sample * 25:
		var position := Vector3i(
			random.randi_range(-1, 32), random.randi_range(-1, 32), random.randi_range(-1, 32)
		)
		grid.set_voxel(position, random.randi_range(0, count))
	return grid


static func build_native(grid: VoxelGrid, palette: VoxelPalette, key: Vector3i) -> Dictionary:
	var materials := VoxelMesher.PaletteTable.new(palette)
	var table := VoxelMesher._face_table.duplicate_for_thread()
	var result: Dictionary = ClassDB.class_call_static(
		NATIVE_CLASS,
		&"build_arrays",
		VoxelMesher.build_padded(grid, key),
		grid.get_chunk(key),
		materials.to_dictionaries(),
		table.to_dictionaries(),
		VOXEL_SIZE
	)
	return result


static func assert_same_arrays(
	test: GutTest, actual: Dictionary, expected: Dictionary, fixture: String
) -> void:
	for surface in ["opaque", "emissive", "water"]:
		test.assert_true(actual.has(surface), "%s has surface %s" % [fixture, surface])
		if not actual.has(surface):
			continue
		var arrays: Array = actual[surface]
		var reference: Array = expected[surface]
		test.assert_eq(arrays.size(), reference.size(), "%s %s slots" % [fixture, surface])
		for index in mini(arrays.size(), reference.size()):
			test.assert_true(
				var_to_bytes(arrays[index]) == var_to_bytes(reference[index]),
				"%s %s array %d is byte-identical" % [fixture, surface, index]
			)
