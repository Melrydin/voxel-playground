# gdlint: disable=max-file-lines
extends GutTest

const NATIVE_CLASS := &"VoxelMesherNative"
const VOXEL_SIZE := 0.05


func test_perf_21_4() -> void:
	assert_true(
		PackedChunk.build(VoxelGrid.new(), DefaultPalette.build(), Vector3i.ZERO).opaque.is_empty()
	)


func test_perf_21_5() -> void:
	var grid := VoxelGrid.new()
	var palette := DefaultPalette.build()
	grid.set_voxel(Vector3i.ONE, palette.id_of(&"brick"))
	assert_eq(PackedChunk.build(grid, palette, Vector3i.ZERO).opaque.size(), 48)


func test_packed_expansion_matches_classic_arrays() -> void:
	var palette := DefaultPalette.build()
	_remap_brick(palette)
	var key := Vector3i(-1, 1, 2)
	var grid := _make_packed_fixture(palette, key)
	var packed := PackedChunk.build_gdscript(grid, palette, key)
	var first := QuadCodec.unpack(packed.opaque.slice(0, QuadCodec.BYTE_SIZE))
	assert_eq(first.cell, Vector3i(4, 4, 4))
	assert_eq(first.column, 255)
	assert_eq(first.ao, PackedInt32Array([2, 3, 3, 3]))
	assert_true(first.flip)
	assert_false(packed.emissive.is_empty())
	assert_false(packed.water.is_empty())
	_assert_same_arrays(
		PackedChunk.expand(packed, VOXEL_SIZE),
		VoxelMesher.build_chunk_arrays_gdscript(grid, palette, key, VOXEL_SIZE),
		"packed mixed chunk"
	)


func test_packed_conflicting_variations_require_classic_arrays() -> void:
	var palette := DefaultPalette.build()
	var brick := palette.id_of(&"brick")
	var water := palette.id_of(&"water")
	palette.color_ids.resize(water + 1)
	palette.color_ids[brick] = 255
	palette.color_ids[water] = 255
	var grid := VoxelGrid.new()
	grid.set_voxel(Vector3i.ONE, brick)
	grid.set_voxel(Vector3i.ONE * 3, water)
	var packed := PackedChunk.build_gdscript(grid, palette, Vector3i.ZERO)
	assert_true(packed.requires_classic)
	assert_true(PackedChunk.expand(packed, VOXEL_SIZE).is_empty())
	assert_true(PackedChunk.build(grid, palette, Vector3i.ZERO).requires_classic)


func test_packed_native_failure_normalizes_to_classic_shape() -> void:
	var result := PackedChunk.normalize_native_result({})
	assert_true(result.requires_classic)
	assert_true(result.opaque.is_empty() and result.emissive.is_empty() and result.water.is_empty())
	assert_true(result.variations.is_empty())
	assert_true(PackedChunk.expand(result, VOXEL_SIZE).is_empty())


func test_packed_expand_rejects_malformed_record() -> void:
	var data := {
		"opaque": PackedByteArray([1, 2, 3]),
		"emissive": PackedByteArray(),
		"water": PackedByteArray(),
		"variations": {},
		"requires_classic": false,
	}
	assert_true(PackedChunk.expand(data, VOXEL_SIZE).is_empty())
	assert_push_error("malformed packed record")


func test_packed_native_bytes_match_script() -> void:
	if not _require_native_build_arrays():
		return
	var available := ClassDB.class_has_method(NATIVE_CLASS, &"build_packed")
	assert_true(available, "The native extension must expose build_packed.")
	if not available:
		return
	var palette := DefaultPalette.build()
	_remap_brick(palette)
	var key := Vector3i(-1, 1, 2)
	var random := RandomNumberGenerator.new()
	random.seed = 1
	_assert_same_packed(_make_packed_fixture(palette, key), palette, key)
	_assert_same_packed(VoxelGrid.new(), palette, key)
	for index in 12:
		_assert_same_packed(_make_random_grid(palette, random, index), palette, Vector3i.ZERO)


func _assert_same_packed(grid: VoxelGrid, palette: VoxelPalette, key: Vector3i) -> void:
	var actual := PackedChunk._build_native(grid, palette, key)
	var expected := PackedChunk.build_gdscript(grid, palette, key)
	for surface in ["opaque", "emissive", "water"]:
		assert_eq(actual[surface], expected[surface], "%s records at %s" % [surface, key])
	assert_eq_deep(actual.variations, expected.variations)
	assert_false(actual.requires_classic)
	assert_false(expected.requires_classic)
	_assert_same_arrays(
		PackedChunk.expand(actual, VOXEL_SIZE),
		VoxelMesher.build_chunk_arrays_gdscript(grid, palette, key, VOXEL_SIZE),
		"packed expansion at %s" % key
	)


static func _remap_brick(palette: VoxelPalette) -> void:
	var brick := palette.id_of(&"brick")
	palette.color_ids.resize(brick + 1)
	palette.color_ids[brick] = 255


static func _make_packed_fixture(palette: VoxelPalette, key: Vector3i) -> VoxelGrid:
	var grid := VoxelGrid.new()
	var origin := key * VoxelGrid.CHUNK_SIZE
	var brick := palette.id_of(&"brick")
	grid.set_voxel(origin + Vector3i(4, 4, 4), brick)
	grid.set_voxel(origin + Vector3i(5, 3, 3), palette.id_of(&"hidden"))
	grid.fill_box(origin + Vector3i(8, 8, 8), origin + Vector3i(11, 9, 10), brick)
	grid.fill_box(
		origin + Vector3i(17, 8, 8), origin + Vector3i(18, 8, 10), palette.id_of(&"water")
	)
	grid.set_voxel(origin + Vector3i(24, 8, 8), palette.id_of(&"window_glow"))
	grid.set_voxel(origin + Vector3i(31, 8, 8), brick)
	grid.set_voxel(origin + Vector3i(32, 8, 8), palette.id_of(&"hidden"))
	return grid


func test_extension_loads() -> void:
	if not VoxelMesher.has_native_binary() and not OS.has_environment("VOXEL_REQUIRE_NATIVE"):
		pending("Build voxel_native to exercise the native backend.")
		return
	assert_true(ClassDB.class_exists(NATIVE_CLASS), "The native mesher must register.")


func test_parity_random_chunks() -> void:
	if not _require_native_build_arrays():
		return
	var palette := DefaultPalette.build()
	var random := RandomNumberGenerator.new()
	random.seed = 93227
	for sample in 50:
		var grid := _make_random_grid(palette, random, sample)
		_assert_same_arrays(
			_build_native(grid, palette, Vector3i.ZERO),
			VoxelMesher.build_chunk_arrays_gdscript(grid, palette, Vector3i.ZERO, VOXEL_SIZE),
			"random chunk %d" % sample
		)


func test_parity_overworld_chunks() -> void:
	if not _require_native_build_arrays():
		return
	var palette := DefaultPalette.build()
	var params := OverworldParams.new()
	params.map_size = 320
	params.ground_y = 10
	params.river_width = 28
	params.river_meander = 17
	params.forest_band = 40
	var blueprint := params.create_blueprint() as OverworldBlueprint
	var grid := VoxelGrid.new()
	blueprint.build_terrain_region(grid, palette, Rect2i(0, 0, params.map_size, params.map_size))
	for row in 10:
		var depth := row * VoxelGrid.CHUNK_SIZE + 16
		var river := floori(blueprint.layout.river_center(depth) / VoxelGrid.CHUNK_SIZE)
		var path := floori(blueprint.layout.path_center(depth) / VoxelGrid.CHUNK_SIZE)
		for column in [river, path]:
			var key := Vector3i(column, 0, row)
			_assert_same_arrays(
				_build_native(grid, palette, key),
				VoxelMesher.build_chunk_arrays_gdscript(grid, palette, key, VOXEL_SIZE),
				"overworld chunk %s" % key
			)


func test_parity_empty_border() -> void:
	if not _require_native_build_arrays():
		return
	var palette := DefaultPalette.build()
	var grid := VoxelGrid.new()
	var key := Vector3i(-1, 0, -1)
	var origin := key * VoxelGrid.CHUNK_SIZE
	grid.fill_box(origin, origin + Vector3i(31, 0, 31), palette.id_of(&"brick"))
	grid.set_voxel(origin + Vector3i(0, 1, 0), palette.id_of(&"window_glow"))
	grid.set_voxel(origin + Vector3i(31, 1, 31), palette.id_of(&"water"))
	_assert_same_arrays(
		_build_native(grid, palette, key),
		VoxelMesher.build_chunk_arrays_gdscript(grid, palette, key, VOXEL_SIZE),
		"map edge with empty neighbours"
	)

	var empty := VoxelGrid.new()
	_assert_same_arrays(
		_build_native(empty, palette, key),
		VoxelMesher.build_chunk_arrays_gdscript(empty, palette, key, VOXEL_SIZE),
		"empty chunk"
	)


func test_parallel_calls_equal_serial() -> void:
	if not _require_native_build_arrays():
		return
	var jobs: Array[Callable] = []
	var expected: Array[Dictionary] = []
	var results: Array[Dictionary] = []
	results.resize(16)
	var random := RandomNumberGenerator.new()
	random.seed = 21853
	for index in results.size():
		var palette := DefaultPalette.build()
		var grid := _make_random_grid(palette, random, index)
		expected.append(_build_native(grid, palette, Vector3i.ZERO))
		jobs.append(_build_native.bind(grid, palette, Vector3i.ZERO))
	var run_one := func(index: int) -> void: results[index] = jobs[index].call()
	var task := WorkerThreadPool.add_group_task(run_one, jobs.size(), jobs.size())
	WorkerThreadPool.wait_for_group_task_completion(task)
	for index in results.size():
		_assert_same_arrays(results[index], expected[index], "parallel chunk %d" % index)


func test_benchmark_200_chunks() -> void:
	if not _require_native_build_arrays():
		return
	var random := RandomNumberGenerator.new()
	random.seed = 8369
	var palette := DefaultPalette.build()
	var grids: Array[VoxelGrid] = []
	for index in 20:
		grids.append(_make_random_grid(palette, random, index))
	VoxelMesher.build_chunk_arrays_gdscript(grids[0], palette, Vector3i.ZERO, VOXEL_SIZE)
	_build_native(grids[0], palette, Vector3i.ZERO)
	var start := Time.get_ticks_usec()
	for index in 200:
		VoxelMesher.build_chunk_arrays_gdscript(
			grids[index % grids.size()], palette, Vector3i.ZERO, VOXEL_SIZE
		)
	var script_time := Time.get_ticks_usec() - start
	start = Time.get_ticks_usec()
	for index in 200:
		_build_native(grids[index % grids.size()], palette, Vector3i.ZERO)
	var native_time := Time.get_ticks_usec() - start
	Log.info(
		(
			"200 chunks: GDScript %.1f ms, native %.1f ms (%.2fx)"
			% [script_time / 1000.0, native_time / 1000.0, float(script_time) / native_time]
		),
		"NativeMesher"
	)
	assert_gt(native_time, 0)


## Pins the native output on shapes that stress every bit of a row and every border of the padding.
func test_parity_edge_fixtures() -> void:
	if not _require_native_build_arrays():
		return
	var palette := DefaultPalette.build()
	var grids := _fixture_grids(palette)
	for fixture: String in grids:
		var grid: VoxelGrid = grids[fixture]
		_assert_same_arrays(
			_build_native(grid, palette, Vector3i.ZERO),
			VoxelMesher.build_chunk_arrays_gdscript(grid, palette, Vector3i.ZERO, VOXEL_SIZE),
			fixture
		)


func test_parity_32_seeds() -> void:
	if not _require_native_build_arrays():
		return
	var palette := DefaultPalette.build()
	var random := RandomNumberGenerator.new()
	for seed_value in 32:
		random.seed = 7000 + seed_value
		var grid := _make_random_grid(palette, random, seed_value % 7)
		_assert_same_arrays(
			_build_native(grid, palette, Vector3i.ZERO),
			VoxelMesher.build_chunk_arrays_gdscript(grid, palette, Vector3i.ZERO, VOXEL_SIZE),
			"seed %d" % seed_value
		)


func _fixture_grids(palette: VoxelPalette) -> Dictionary:
	var brick := palette.id_of(&"brick")
	var grids := {}
	grids["empty"] = VoxelGrid.new()
	var full := VoxelGrid.new()
	full.fill_box(Vector3i.ZERO, Vector3i.ONE * 31, brick)
	grids["full"] = full
	var checker := VoxelGrid.new()
	var earth := VoxelGrid.new()
	var hidden := VoxelGrid.new()
	for x in 32:
		for y in 32:
			for z in 32:
				var cell := Vector3i(x, y, z)
				if (x + y + z) % 2 == 0:
					checker.set_voxel(cell, brick)
				earth.set_voxel(cell, palette.id_of(&"water") if y > 20 else palette.id_of(&"dirt"))
				hidden.set_voxel(cell, palette.id_of(&"hidden") if (x + z) % 3 == 0 else brick)
	grids["checkerboard"] = checker
	grids["water over earth"] = earth
	grids["hidden mixed with brick"] = hidden
	for face in 6:
		grids["padding layer %d" % face] = _padding_layer(brick, face)
	return grids


## Only the one-voxel border outside the chunk is filled, so every face of the border voxels is hidden or open.
func _padding_layer(material: int, face: int) -> VoxelGrid:
	var grid := VoxelGrid.new()
	var axis := face / 2
	var layer := -1 if face % 2 == 0 else 32
	for a in range(-1, 33):
		for b in range(-1, 33):
			var cell := Vector3i.ZERO
			cell[axis] = layer
			cell[(axis + 1) % 3] = a
			cell[(axis + 2) % 3] = b
			grid.set_voxel(cell, material)
	grid.fill_box(Vector3i(0, 0, 0), Vector3i(31, 0, 31), material)
	return grid


func _require_native_build_arrays() -> bool:
	if not VoxelMesher.has_native_binary() and not OS.has_environment("VOXEL_REQUIRE_NATIVE"):
		pending("Build voxel_native to exercise the native backend.")
		return false
	var available := ClassDB.class_has_method(NATIVE_CLASS, &"build_arrays")
	assert_true(available, "The native extension must expose build_arrays.")
	return available


func _make_random_grid(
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


static func _build_native(grid: VoxelGrid, palette: VoxelPalette, key: Vector3i) -> Dictionary:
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


func _assert_same_arrays(actual: Dictionary, expected: Dictionary, fixture: String) -> void:
	for surface in ["opaque", "emissive", "water"]:
		assert_true(actual.has(surface), "%s has surface %s" % [fixture, surface])
		if not actual.has(surface):
			continue
		var arrays: Array = actual[surface]
		var reference: Array = expected[surface]
		assert_eq(arrays.size(), reference.size(), "%s %s slots" % [fixture, surface])
		for index in mini(arrays.size(), reference.size()):
			assert_true(
				var_to_bytes(arrays[index]) == var_to_bytes(reference[index]),
				"%s %s array %d is byte-identical" % [fixture, surface, index]
			)


func test_native_defaults_to_enabled() -> void:
	if not _require_native_build_arrays():
		return
	assert_true(VoxelMesher.use_native)


func test_fallback_when_native_disabled() -> void:
	var palette := DefaultPalette.build()
	var grid := VoxelGrid.new()
	grid.set_voxel(Vector3i.ONE, palette.id_of(&"brick"))
	var enabled: bool = VoxelMesher.use_native
	VoxelMesher.use_native = false
	var arrays := VoxelMesher.build_chunk_arrays(grid, palette, Vector3i.ZERO, VOXEL_SIZE)
	var backend := VoxelMesher.backend_id()
	VoxelMesher.use_native = enabled
	assert_eq(backend, "gdscript")
	assert_eq((arrays.opaque[Mesh.ARRAY_VERTEX] as PackedVector3Array).size(), 24)
	assert_eq((arrays.opaque[Mesh.ARRAY_INDEX] as PackedInt32Array).size(), 36)
	assert_true(arrays.emissive.is_empty())
	assert_true(arrays.water.is_empty())


func test_backend_id_in_cache_key() -> void:
	if not _require_native_build_arrays():
		return
	var enabled: bool = VoxelMesher.use_native
	var params := OverworldParams.new()
	var assets: Dictionary[StringName, VoxelAsset] = {}
	VoxelMesher.use_native = false
	var script_asset_key := AssetLibrary.cache_key("res://tests", VOXEL_SIZE, assets)
	var script_world_key := WorldGenerator.cache_key_for(params, "same asset key")
	VoxelMesher.use_native = true
	var native_asset_key := AssetLibrary.cache_key("res://tests", VOXEL_SIZE, assets)
	var native_world_key := WorldGenerator.cache_key_for(params, "same asset key")
	var backend := VoxelMesher.backend_id()
	VoxelMesher.use_native = enabled
	assert_true(backend.begins_with("native-"))
	assert_ne(script_asset_key, native_asset_key)
	assert_ne(script_world_key, native_world_key)


func test_native_overworld_columns_match_gdscript() -> void:
	if not _require_native_build_arrays():
		return
	var has_columns := ClassDB.class_has_method(NATIVE_CLASS, &"build_overworld_columns")
	assert_true(has_columns, "The native extension must build Overworld columns.")
	if not has_columns:
		return
	var enabled := VoxelMesher.use_native
	var palette := DefaultPalette.build()
	var params := OverworldParams.new()
	params.map_size = 319
	params.river_width = 23
	params.river_meander = 11
	params.forest_band = 36
	params.flower_density = 0.14
	params.grass_tuft_density = 0.3
	for ground in [0, 32]:
		params.ground_y = ground
		params.world_seed = -1739 + ground
		var layout_params := params.duplicate() as OverworldParams
		if ground == 32:
			layout_params.world_seed += 113
			layout_params.ground_y += 2
			layout_params.flower_density = 0.0
			layout_params.grass_tuft_density = 0.0
		var layout := OverworldLayout.new(layout_params)
		for area in [Rect2i(-1, -1, 142, 135), Rect2i(1, 161, 318, 159), Rect2i(297, 29, 65, 110)]:
			var context := OverworldTerrain._make_context(
				VoxelGrid.new(),
				palette,
				params,
				layout,
				area.intersection(Rect2i(0, 0, params.map_size, params.map_size))
			)
			assert_false(OverworldTerrain._build_native_columns(context).is_empty())
			var reference := VoxelGrid.new()
			VoxelMesher.use_native = false
			OverworldTerrain.build_region(reference, palette, params, layout, area)
			var actual := VoxelGrid.new()
			VoxelMesher.use_native = true
			OverworldTerrain.build_region(actual, palette, params, layout, area)
			assert_eq(actual.chunk_keys(), reference.chunk_keys(), "chunk order for %s" % area)
			for key in reference.chunk_keys():
				assert_true(
					actual.get_chunk(key) == reference.get_chunk(key),
					"ground %d, area %s, chunk %s" % [ground, area, key]
				)
	VoxelMesher.use_native = enabled


# Reihenfolge der 27 Nachbarn (ohne native Bibliothek lauffähig)
func test_perf_28_1() -> void:
	var grid := _make_random_grid(DefaultPalette.build(), RandomNumberGenerator.new(), 3)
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
func test_perf_28_2() -> void:
	if not _require_neighbour_build():
		return
	var palette := DefaultPalette.build()
	var grid := VoxelGrid.new()
	var key := Vector3i(-1, 0, -1)
	var origin := key * VoxelGrid.CHUNK_SIZE
	grid.fill_box(origin, origin + Vector3i(31, 0, 31), palette.id_of(&"brick"))
	_assert_same_arrays(
		_neighbour_native(grid, palette, key), _reference(grid, palette, key), "edge"
	)
	_assert_same_arrays(
		_neighbour_native(VoxelGrid.new(), palette, key),
		_reference(VoxelGrid.new(), palette, key),
		"empty"
	)


# Nur der Eck-Nachbar ist belegt: sein Voxel (0,0,0) ist die diagonale AO-Probe des Eckvoxels
func test_perf_28_3() -> void:
	if not _require_neighbour_build():
		return
	var palette := DefaultPalette.build()
	var grid := VoxelGrid.new()
	grid.set_voxel(Vector3i(31, 31, 31), palette.id_of(&"brick"))
	var without := _neighbour_native(grid, palette, Vector3i.ZERO)
	grid.set_voxel(Vector3i(32, 32, 32), palette.id_of(&"brick"))
	var with_corner := _neighbour_native(grid, palette, Vector3i.ZERO)
	_assert_same_arrays(with_corner, _reference(grid, palette, Vector3i.ZERO), "corner neighbour")
	assert_ne(
		var_to_bytes(with_corner.opaque[Mesh.ARRAY_COLOR]),
		var_to_bytes(without.opaque[Mesh.ARRAY_COLOR])
	)


# Parallele Aufrufe auf einem geteilten Grid
func test_perf_28_4() -> void:
	if not _require_neighbour_build():
		return
	var palette := DefaultPalette.build()
	var random := RandomNumberGenerator.new()
	random.seed = 28
	var grid := _make_random_grid(palette, random, 5)
	var expected := _neighbour_native(grid, palette, Vector3i.ZERO)
	var results: Array[Dictionary] = []
	results.resize(16)
	var run_one := func(index: int) -> void:
		results[index] = _neighbour_native(grid, palette, Vector3i.ZERO)
	WorkerThreadPool.wait_for_group_task_completion(
		WorkerThreadPool.add_group_task(run_one, 16, 16)
	)
	for index in 16:
		_assert_same_arrays(results[index], expected, "parallel %d" % index)


# Veraltete Bibliothek: ohne die Methode gleiche Arrays über den alten Pfad
func test_perf_28_5() -> void:
	var palette := DefaultPalette.build()
	var random := RandomNumberGenerator.new()
	random.seed = 29
	var grid := _make_random_grid(palette, random, 4)
	var had_method: bool = VoxelMesher._has_neighbour_build
	VoxelMesher._has_neighbour_build = false
	var fallback := _neighbour_native(grid, palette, Vector3i.ZERO)
	VoxelMesher._has_neighbour_build = had_method
	_assert_same_arrays(fallback, _reference(grid, palette, Vector3i.ZERO), "stale library")


func test_neighbour_parity_32_seeds() -> void:
	if not _require_neighbour_build():
		return
	var palette := DefaultPalette.build()
	var random := RandomNumberGenerator.new()
	for seed_value in range(7000, 7032):
		random.seed = seed_value
		var grid := _make_random_grid(palette, random, seed_value % 7)
		_assert_same_arrays(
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
		_assert_same_arrays(
			_neighbour_native(grid, palette, key),
			_reference(grid, palette, key),
			"overworld region %s chunk %s" % [region, key]
		)


func _require_neighbour_build() -> bool:
	if not _require_native_build_arrays():
		return false
	var available := ClassDB.class_has_method(NATIVE_CLASS, &"build_arrays_from_neighbours")
	assert_true(available, "The native extension must expose build_arrays_from_neighbours.")
	return available


static func _reference(grid: VoxelGrid, palette: VoxelPalette, key: Vector3i) -> Dictionary:
	if ClassDB.class_exists(NATIVE_CLASS):
		return _build_native(grid, palette, key)
	return VoxelMesher.build_chunk_arrays_gdscript(grid, palette, key, VOXEL_SIZE)


static func _neighbour_native(grid: VoxelGrid, palette: VoxelPalette, key: Vector3i) -> Dictionary:
	return VoxelMesher.build_chunk_arrays(grid, palette, key, VOXEL_SIZE, true)
