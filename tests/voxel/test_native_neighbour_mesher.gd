extends GutTest

const Support = preload("res://tests/voxel/native_mesher_test_support.gd")
const NATIVE_CLASS := Support.NATIVE_CLASS
const VOXEL_SIZE := Support.VOXEL_SIZE


# Reihenfolge der 27 Nachbarn (ohne native Bibliothek lauffähig)
func test_neighbour_chunks_keep_their_expected_order() -> void:
	var grid := Support.make_random_grid(DefaultPalette.build(), RandomNumberGenerator.new(), 3)
	var key := Vector3i(0, 0, 0)
	var chunks := VoxelMesher.neighbour_chunks(grid, key)
	assert_eq(chunks.size(), 27)
	assert_eq(chunks[13], grid.get_chunk(key))
	assert_eq(chunks[0], grid.get_chunk(key + Vector3i(-1, -1, -1)))
	assert_eq(chunks[14], grid.get_chunk(key + Vector3i(1, 0, 0)))
	assert_eq(chunks[16], grid.get_chunk(key + Vector3i(0, 1, 0)))
	assert_eq(chunks[22], grid.get_chunk(key + Vector3i(0, 0, 1)))
	assert_eq(chunks[26], grid.get_chunk(key + Vector3i(1, 1, 1)))


# Leere Nachbarn am Kartenrand
func test_edge_and_empty_neighbours_match_the_reference() -> void:
	if not _require_neighbour_build():
		return
	var palette := DefaultPalette.build()
	var grid := VoxelGrid.new()
	var key := Vector3i(-1, 0, -1)
	var origin := key * VoxelGrid.CHUNK_SIZE
	grid.fill_box(origin, origin + Vector3i(31, 0, 31), palette.id_of(&"brick"))
	Support.assert_same_arrays(
		self, _neighbour_native(grid, palette, key), _reference(grid, palette, key), "edge"
	)
	Support.assert_same_arrays(
		self,
		_neighbour_native(VoxelGrid.new(), palette, key),
		_reference(VoxelGrid.new(), palette, key),
		"empty"
	)


# Nur der Eck-Nachbar ist belegt: sein Voxel (0,0,0) ist die diagonale AO-Probe des Eckvoxels
func test_corner_neighbour_changes_the_diagonal_ao() -> void:
	if not _require_neighbour_build():
		return
	var palette := DefaultPalette.build()
	var grid := VoxelGrid.new()
	grid.set_voxel(Vector3i(31, 31, 31), palette.id_of(&"brick"))
	var without := _neighbour_native(grid, palette, Vector3i.ZERO)
	grid.set_voxel(Vector3i(32, 32, 32), palette.id_of(&"brick"))
	var with_corner := _neighbour_native(grid, palette, Vector3i.ZERO)
	Support.assert_same_arrays(
		self, with_corner, _reference(grid, palette, Vector3i.ZERO), "corner neighbour"
	)
	assert_ne(
		var_to_bytes(with_corner.opaque[Mesh.ARRAY_COLOR]),
		var_to_bytes(without.opaque[Mesh.ARRAY_COLOR])
	)


# Parallele Aufrufe auf einem geteilten Grid
func test_parallel_calls_on_a_shared_grid_agree() -> void:
	if not _require_neighbour_build():
		return
	var palette := DefaultPalette.build()
	var random := RandomNumberGenerator.new()
	random.seed = 28
	var grid := Support.make_random_grid(palette, random, 5)
	var expected := _neighbour_native(grid, palette, Vector3i.ZERO)
	var results: Array[Dictionary] = []
	results.resize(16)
	var run_one := func(index: int) -> void:
		results[index] = _neighbour_native(grid, palette, Vector3i.ZERO)
	WorkerThreadPool.wait_for_group_task_completion(
		WorkerThreadPool.add_group_task(run_one, 16, 16)
	)
	for index in 16:
		Support.assert_same_arrays(self, results[index], expected, "parallel %d" % index)


# Veraltete Bibliothek: ohne die Methode warnt der Mesher einmalig und liefert leere Oberflächen
func test_stale_library_warns_once_and_yields_empty_surfaces() -> void:
	var palette := DefaultPalette.build()
	var random := RandomNumberGenerator.new()
	random.seed = 29
	var grid := Support.make_random_grid(palette, random, 4)
	var had_method: bool = VoxelMesher._has_neighbour_build
	var previous_reports := NativeExtension._reported
	VoxelMesher._has_neighbour_build = false
	NativeExtension._reported = {}
	var fallback := _neighbour_native(grid, palette, Vector3i.ZERO)
	VoxelMesher._has_neighbour_build = had_method
	NativeExtension._reported = previous_reports
	assert_true(
		fallback.opaque.is_empty() and fallback.emissive.is_empty() and fallback.water.is_empty(),
		"stale library yields empty surfaces"
	)
	assert_push_error("voxel_native is not loaded or too old")


func test_neighbour_parity_32_seeds() -> void:
	if not _require_neighbour_build():
		return
	var palette := DefaultPalette.build()
	var random := RandomNumberGenerator.new()
	for seed_value in range(7000, 7032):
		random.seed = seed_value
		var grid := Support.make_random_grid(palette, random, seed_value % 7)
		Support.assert_same_arrays(
			self,
			_neighbour_native(grid, palette, Vector3i.ZERO),
			_reference(grid, palette, Vector3i.ZERO),
			"neighbour seed %d" % seed_value
		)


func test_neighbour_parity_overworld_region() -> void:
	if not _require_neighbour_build():
		return
	var palette := DefaultPalette.build()
	var params := OverworldParams.new()
	var blueprint := params.create_blueprint() as OverworldBlueprint
	var grid := VoxelGrid.new()
	var region := Vector3i(1, 0, 1)
	var size := params.terrain_region_chunks * VoxelGrid.CHUNK_SIZE
	blueprint.build_terrain_region(grid, palette, Rect2i(size, size, size, size).grow(1))
	var keys := RegionBuild.own_chunks(grid, region, params.terrain_region_chunks)
	assert_gte(keys.size(), params.terrain_region_chunks * params.terrain_region_chunks)
	for key in keys:
		Support.assert_same_arrays(
			self,
			_neighbour_native(grid, palette, key),
			_reference(grid, palette, key),
			"overworld region %s chunk %s" % [region, key]
		)


## A bad neighbour list must come back as an empty result and not read out of bounds.
func test_native_rejects_malformed_neighbour_lists() -> void:
	if not _require_neighbour_build():
		return
	var palette := DefaultPalette.build()
	var materials := VoxelMesher.PaletteTable.new(palette).to_dictionaries()
	var faces := VoxelMesher._face_table.duplicate_for_thread().to_dictionaries()
	var valid: Array = []
	for index in 27:
		valid.append(PackedByteArray())
	var wrong_count := valid.slice(0, 26)
	var wrong_size := valid.duplicate()
	wrong_size[13] = PackedByteArray([1, 2, 3])
	var wrong_type := valid.duplicate()
	wrong_type[5] = 7
	for neighbours: Array in [wrong_count, wrong_size, wrong_type]:
		var result: Dictionary = ClassDB.class_call_static(
			NATIVE_CLASS, &"build_arrays_from_neighbours", neighbours, materials, faces, VOXEL_SIZE
		)
		assert_true(result.is_empty())
	assert_engine_error_count(3)


func _require_neighbour_build() -> bool:
	if not Support.require_native_build_arrays(self):
		return false
	var available := ClassDB.class_has_method(NATIVE_CLASS, &"build_arrays_from_neighbours")
	assert_true(available, "The native extension must expose build_arrays_from_neighbours.")
	return available


static func _reference(grid: VoxelGrid, palette: VoxelPalette, key: Vector3i) -> Dictionary:
	return Support.build_native(grid, palette, key)


static func _neighbour_native(grid: VoxelGrid, palette: VoxelPalette, key: Vector3i) -> Dictionary:
	return VoxelMesher.build_chunk_arrays(grid, palette, key, VOXEL_SIZE)
