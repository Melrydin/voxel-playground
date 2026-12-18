extends GutTest

var palette: VoxelPalette


func before_each() -> void:
	palette = DefaultPalette.build()


func _count_faces(surface: Array) -> int:
	if surface.is_empty():
		return 0
	return (surface[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 6


func _mesh(grid: VoxelGrid, key: Vector3i = Vector3i.ZERO) -> Dictionary:
	return VoxelMesher.build_chunk_arrays(grid, palette, key, 0.05)


func test_single_voxel_has_six_faces() -> void:
	var grid := VoxelGrid.new()
	grid.set_voxel(Vector3i(1, 1, 1), palette.id_of(&"brick"))
	var arrays := _mesh(grid)
	assert_eq(_count_faces(arrays.opaque), 6)
	assert_true(arrays.emissive.is_empty())


## The shared face is culled, and the remaining faces of the pair merge into one quad per side.
func test_two_adjacent_voxels_share_no_face() -> void:
	var grid := VoxelGrid.new()
	grid.fill_box(Vector3i(1, 1, 1), Vector3i(2, 1, 1), palette.id_of(&"brick"))
	assert_eq(_count_faces(_mesh(grid).opaque), 6)


## The shared face sits on a chunk border; culling must look into the neighbour chunk.
func test_no_face_between_chunks() -> void:
	var grid := VoxelGrid.new()
	grid.fill_box(Vector3i(31, 0, 0), Vector3i(32, 0, 0), palette.id_of(&"brick"))
	assert_eq(_count_faces(_mesh(grid).opaque), 5)
	assert_eq(_count_faces(_mesh(grid, Vector3i(1, 0, 0)).opaque), 5)


## Hidden occluders give the one visible top face a different AO level at each corner.
func test_ao_shades_on_emitted_corners() -> void:
	var grid := VoxelGrid.new()
	grid.set_voxel(Vector3i.ONE, palette.id_of(&"brick"))
	var hidden := palette.id_of(&"hidden")
	grid.set_voxel(Vector3i(0, 2, 1), hidden)
	grid.set_voxel(Vector3i(1, 2, 0), hidden)
	grid.set_voxel(Vector3i(2, 2, 0), hidden)
	var surface: Array = (
		VoxelMesher.build_chunk_arrays_gdscript(grid, palette, Vector3i.ZERO, 1.0).opaque
	)
	var vertices: PackedVector3Array = surface[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = surface[Mesh.ARRAY_NORMAL]
	var colors: PackedColorArray = surface[Mesh.ARRAY_COLOR]
	var top_shades: Dictionary[Vector3, float] = {}
	for index in vertices.size():
		if normals[index] == Vector3.UP:
			top_shades[vertices[index]] = colors[index].r
	assert_eq(top_shades.size(), 4)
	assert_almost_eq(top_shades.get(Vector3(1, 2, 1), -1.0), 0.45, 0.0001)
	assert_almost_eq(top_shades.get(Vector3(2, 2, 1), -1.0), 0.65, 0.0001)
	assert_almost_eq(top_shades.get(Vector3(1, 2, 2), -1.0), 0.83, 0.0001)
	assert_almost_eq(top_shades.get(Vector3(2, 2, 2), -1.0), 1.0, 0.0001)


## A wall standing in the next chunk must darken the floor's top face at the border.
func test_ao_reads_neighbor_chunk() -> void:
	var flat := VoxelPalette.new()
	var definition := VoxelMaterialDef.new()
	definition.name = &"flat"
	definition.variation = 0.0
	var id := flat.add(definition)
	var grid := VoxelGrid.new()
	grid.fill_box(Vector3i(28, 0, 0), Vector3i(31, 0, 3), id)
	grid.fill_box(Vector3i(32, 1, 0), Vector3i(32, 1, 3), id)
	var arrays := VoxelMesher.build_chunk_arrays(grid, flat, Vector3i.ZERO, 0.05)
	var vertices: PackedVector3Array = arrays.opaque[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays.opaque[Mesh.ARRAY_NORMAL]
	var colors: PackedColorArray = arrays.opaque[Mesh.ARRAY_COLOR]
	var edge := -1.0
	var free := -1.0
	for i in vertices.size():
		if normals[i] != Vector3.UP or not is_equal_approx(vertices[i].y, 0.05):
			continue
		if is_equal_approx(vertices[i].x, 32 * 0.05):
			edge = colors[i].g
		if is_equal_approx(vertices[i].x, 28 * 0.05):
			free = colors[i].g
	assert_gt(free, 0.0)
	assert_gt(edge, 0.0)
	assert_lt(edge, free)


## The per-cube brightness jitter happens in the shader; vertex colours only carry the
## material, face shade and AO, so equal neighbouring faces can later merge into one quad.
func test_vertex_colour_has_no_per_voxel_jitter() -> void:
	var grid := VoxelGrid.new()
	grid.fill_box(Vector3i(1, 1, 1), Vector3i(6, 1, 1), palette.id_of(&"brick"))
	var arrays := _mesh(grid)
	var normals: PackedVector3Array = arrays.opaque[Mesh.ARRAY_NORMAL]
	var colors: PackedColorArray = arrays.opaque[Mesh.ARRAY_COLOR]
	var top_colors := {}
	for index in normals.size():
		if normals[index] == Vector3.UP:
			top_colors[colors[index]] = true
	assert_eq(top_colors.size(), 1, "all top corners see open sky: one colour")


func test_uv_carries_material_variation() -> void:
	var grid := VoxelGrid.new()
	grid.set_voxel(Vector3i.ONE, palette.id_of(&"brick"))
	grid.set_voxel(Vector3i(5, 5, 5), palette.id_of(&"window_glow"))
	var arrays := _mesh(grid)
	for surface in [arrays.opaque, arrays.emissive]:
		var uvs: PackedVector2Array = surface[Mesh.ARRAY_TEX_UV]
		assert_eq(uvs.size(), (surface[Mesh.ARRAY_VERTEX] as PackedVector3Array).size())
	var brick := palette.get_def(palette.id_of(&"brick")).variation
	assert_almost_eq((arrays.opaque[Mesh.ARRAY_TEX_UV] as PackedVector2Array)[0].x, brick, 0.0001)


func test_emissive_goes_to_emissive_surface() -> void:
	var grid := VoxelGrid.new()
	grid.set_voxel(Vector3i.ONE, palette.id_of(&"window_glow"))
	var arrays := _mesh(grid)
	assert_true(arrays.opaque.is_empty())
	assert_eq(_count_faces(arrays.emissive), 6)


func test_build_mesh_null_when_empty() -> void:
	var arrays := _mesh(VoxelGrid.new())
	assert_null(VoxelMeshArrays.build_mesh(arrays, null, null))


func test_build_mesh_has_both_surfaces() -> void:
	var grid := VoxelGrid.new()
	grid.set_voxel(Vector3i.ONE, palette.id_of(&"window_glow"))
	grid.set_voxel(Vector3i(5, 5, 5), palette.id_of(&"brick"))
	var mesh := VoxelMeshArrays.build_mesh(_mesh(grid), null, null)
	assert_eq(mesh.get_surface_count(), 2)
	assert_eq(mesh.surface_get_name(0), "opaque")
	assert_eq(mesh.surface_get_name(1), "emissive")


## Worst case for the mesher: every voxel exposes all six faces.
func test_full_chunk_meshes_fast() -> void:
	var grid := VoxelGrid.new()
	var id := palette.id_of(&"brick")
	for z in 32:
		for y in 32:
			for x in 32:
				if (x + y + z) % 2 == 0:
					grid.set_voxel(Vector3i(x, y, z), id)
	var start := Time.get_ticks_msec()
	var arrays := _mesh(grid)
	var elapsed := Time.get_ticks_msec() - start
	Log.info("checkerboard chunk meshed in %d ms" % elapsed, "Perf")
	assert_eq(_count_faces(arrays.opaque), 16384 * 6)
	assert_lt(elapsed, 2000)


## Godot treats clockwise triangles as front faces; the wrong winding makes every face
## invisible from outside, which no face count would notice.
func test_triangles_wind_clockwise_seen_from_outside() -> void:
	var grid := VoxelGrid.new()
	grid.set_voxel(Vector3i(1, 1, 1), palette.id_of(&"brick"))
	var arrays := _mesh(grid)
	var vertices: PackedVector3Array = arrays.opaque[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays.opaque[Mesh.ARRAY_NORMAL]
	var indices: PackedInt32Array = arrays.opaque[Mesh.ARRAY_INDEX]
	for t in range(0, indices.size(), 3):
		var a := vertices[indices[t]]
		var winding := (vertices[indices[t + 1]] - a).cross(vertices[indices[t + 2]] - a)
		assert_lt(winding.dot(normals[indices[t]]), 0.0, "triangle %d" % (t / 3))


## Interior filler: counts as solid for its neighbours but never draws a face itself.
func test_hidden_voxels_cull_neighbours_and_draw_nothing() -> void:
	var grid := VoxelGrid.new()
	grid.set_voxel(Vector3i(1, 1, 1), palette.id_of(&"brick"))
	grid.set_voxel(Vector3i(1, 0, 1), palette.id_of(&"hidden"))
	var arrays := _mesh(grid)
	assert_eq(_count_faces(arrays.opaque), 5, "the face towards the filler is culled")
	var only_filler := VoxelGrid.new()
	only_filler.set_voxel(Vector3i(1, 1, 1), palette.id_of(&"hidden"))
	assert_true(_mesh(only_filler).opaque.is_empty())


## Asset chunks become one mesh: the second part moves by its offset, its indices by the
## first part's vertex count.
func test_merge_offsets_vertices_and_indices() -> void:
	var grid := VoxelGrid.new()
	grid.set_voxel(Vector3i.ZERO, palette.id_of(&"brick"))
	var part := _mesh(grid)
	var merged := VoxelMeshArrays.merge_arrays(
		[part, part] as Array[Dictionary], PackedVector3Array([Vector3.ZERO, Vector3(5, 0, 0)])
	)
	var vertices: PackedVector3Array = merged.opaque[Mesh.ARRAY_VERTEX]
	var indices: PackedInt32Array = merged.opaque[Mesh.ARRAY_INDEX]
	assert_eq(vertices.size(), 48)
	assert_eq(indices.size(), 72)
	assert_eq(vertices[24], vertices[0] + Vector3(5, 0, 0))
	assert_eq(indices[36], indices[0] + 24)
	assert_eq((merged.opaque[Mesh.ARRAY_COLOR] as PackedColorArray).size(), 48)
	assert_eq((merged.opaque[Mesh.ARRAY_TEX_UV] as PackedVector2Array).size(), 48)
	assert_true(merged.emissive.is_empty())


func _quads_facing(surface: Array, normal: Vector3) -> Array[PackedInt32Array]:
	var normals: PackedVector3Array = surface[Mesh.ARRAY_NORMAL]
	var indices: PackedInt32Array = surface[Mesh.ARRAY_INDEX]
	var quads: Array[PackedInt32Array] = []
	for first in range(0, indices.size(), 6):
		if normals[indices[first]] == normal:
			quads.append(indices.slice(first, first + 6))
	return quads


func test_flat_plate_becomes_one_quad_per_side() -> void:
	var grid := VoxelGrid.new()
	grid.fill_box(Vector3i(0, 0, 0), Vector3i(7, 0, 7), palette.id_of(&"brick"))
	assert_eq(_count_faces(_mesh(grid).opaque), 6)


## Merging faces with different corner AO would smear the shadow at the foot of a wall.
func test_greedy_keeps_ao_corners() -> void:
	var grid := VoxelGrid.new()
	grid.fill_box(Vector3i(0, 0, 0), Vector3i(7, 0, 7), palette.id_of(&"brick"))
	grid.set_voxel(Vector3i(4, 1, 4), palette.id_of(&"brick"))
	var surface: Array = _mesh(grid).opaque
	var vertices: PackedVector3Array = surface[Mesh.ARRAY_VERTEX]
	var colors: PackedColorArray = surface[Mesh.ARRAY_COLOR]
	var plate_quads := 0
	for quad in _quads_facing(surface, Vector3.UP):
		var corner_colors := {}
		var low := Vector3.INF
		var high := -Vector3.INF
		for index in quad:
			corner_colors[colors[index]] = true
			low = low.min(vertices[index])
			high = high.max(vertices[index])
		if is_equal_approx(low.y, 0.05):
			plate_quads += 1
			var single := (high - low).is_equal_approx(Vector3(0.05, 0, 0.05))
			assert_true(corner_colors.size() == 1 or single, "uneven AO only on single faces")
	assert_eq(plate_quads, 8 + 4, "the 8 darkened faces around the cube, 4 merged strips")


func test_materials_do_not_merge() -> void:
	var grid := VoxelGrid.new()
	grid.set_voxel(Vector3i(1, 1, 1), palette.id_of(&"brick"))
	grid.set_voxel(Vector3i(2, 1, 1), palette.id_of(&"plaster"))
	assert_eq(_quads_facing(_mesh(grid).opaque, Vector3.UP).size(), 2)


func test_emissive_faces_merge_too() -> void:
	var grid := VoxelGrid.new()
	grid.fill_box(Vector3i(1, 1, 1), Vector3i(4, 1, 1), palette.id_of(&"window_glow"))
	assert_eq(_count_faces(_mesh(grid).emissive), 6)


## Water is drawn by its own shader, so it needs its own surface.
func test_liquid_goes_to_water_surface() -> void:
	var grid := VoxelGrid.new()
	grid.set_voxel(Vector3i.ONE, palette.id_of(&"water"))
	var arrays := _mesh(grid)
	assert_true(arrays.opaque.is_empty())
	assert_eq(_count_faces(arrays.water), 6)


## The water is opaque: river beds and banks under it would only cost triangles.
func test_no_face_between_water_and_ground() -> void:
	var grid := VoxelGrid.new()
	grid.set_voxel(Vector3i(1, 1, 1), palette.id_of(&"dirt"))
	grid.set_voxel(Vector3i(1, 2, 1), palette.id_of(&"water"))
	var arrays := _mesh(grid)
	assert_eq(_count_faces(arrays.opaque), 5, "the dirt top under the water is not drawn")
	assert_eq(_count_faces(arrays.water), 5, "nor the water bottom on the dirt")


## A river crosses many chunks; at a border there must be neither a seam face nor a gap.
func test_water_faces_across_chunk_border_merge() -> void:
	var grid := VoxelGrid.new()
	grid.fill_box(Vector3i(20, 1, 1), Vector3i(43, 1, 4), palette.id_of(&"water"))
	var left := _mesh(grid, Vector3i(0, 0, 0))
	var right := _mesh(grid, Vector3i(1, 0, 0))
	assert_eq(_quads_facing(left.water, Vector3.UP).size(), 1)
	assert_eq(_quads_facing(right.water, Vector3.UP).size(), 1)
	assert_eq(_quads_facing(left.water, Vector3.RIGHT).size(), 0, "no face at x = 31/32")
	assert_eq(_quads_facing(right.water, Vector3.LEFT).size(), 0, "no face at x = 32/31")


func test_build_mesh_names_water_surface() -> void:
	var grid := VoxelGrid.new()
	grid.set_voxel(Vector3i.ONE, palette.id_of(&"water"))
	grid.set_voxel(Vector3i(5, 5, 5), palette.id_of(&"brick"))
	var mesh := VoxelMeshArrays.build_mesh(_mesh(grid), null, null)
	assert_eq(mesh.get_surface_count(), 2)
	assert_eq(mesh.surface_get_name(1), "water")


## Colours come from the season palette in the shader; a material colour baked into COLOR
## would tint every season twice. The plate with a cube on top has both merged and single faces.
func test_vertex_colour_is_grey_shade() -> void:
	var grid := VoxelGrid.new()
	grid.fill_box(Vector3i(0, 0, 0), Vector3i(7, 0, 7), palette.id_of(&"brick"))
	grid.set_voxel(Vector3i(4, 1, 4), palette.id_of(&"oak_leaves"))
	var colors: PackedColorArray = _mesh(grid).opaque[Mesh.ARRAY_COLOR]
	for color in colors:
		assert_almost_eq(color.r, color.g, 0.0001)
		assert_almost_eq(color.g, color.b, 0.0001)
		assert_lt(color.r, 1.0001)


func test_uv_y_carries_material_id() -> void:
	var grid := VoxelGrid.new()
	grid.set_voxel(Vector3i.ONE, palette.id_of(&"bark"))
	var uvs: PackedVector2Array = _mesh(grid).opaque[Mesh.ARRAY_TEX_UV]
	for uv in uvs:
		assert_eq(uv.y, float(palette.id_of(&"bark")))


## Windows and lanterns glow in their own colour: COLOR must not darken them by face shade.
func test_emissive_colour_is_white() -> void:
	var grid := VoxelGrid.new()
	grid.set_voxel(Vector3i.ONE, palette.id_of(&"window_glow"))
	var surface: Array = _mesh(grid).emissive
	for color: Color in surface[Mesh.ARRAY_COLOR]:
		assert_eq(color, Color.WHITE)
	for uv: Vector2 in surface[Mesh.ARRAY_TEX_UV]:
		assert_eq(uv.y, float(palette.id_of(&"window_glow")))


func test_water_colour_is_white() -> void:
	var grid := VoxelGrid.new()
	grid.set_voxel(Vector3i.ONE, palette.id_of(&"water"))
	var surface: Array = _mesh(grid).water
	for color: Color in surface[Mesh.ARRAY_COLOR]:
		assert_eq(color, Color.WHITE)
	for uv: Vector2 in surface[Mesh.ARRAY_TEX_UV]:
		assert_eq(uv.y, float(palette.id_of(&"water")))


## An asset's grid uses file-local ids; UV.y must carry the world palette column instead.
func test_uv_y_uses_the_palette_colour_column() -> void:
	var local := VoxelPalette.new()
	local.add(palette.get_def(palette.id_of(&"bark")))
	local.color_ids = PackedInt32Array([0, palette.id_of(&"bark")])
	var grid := VoxelGrid.new()
	grid.set_voxel(Vector3i.ONE, 1)
	var arrays := VoxelMesher.build_chunk_arrays(grid, local, Vector3i.ZERO, 0.05)
	for uv: Vector2 in arrays.opaque[Mesh.ARRAY_TEX_UV]:
		assert_eq(uv.y, float(palette.id_of(&"bark")))


func _all_surfaces_grid() -> VoxelGrid:
	var grid := VoxelGrid.new()
	grid.set_voxel(Vector3i(1, 1, 1), palette.id_of(&"brick"))
	grid.set_voxel(Vector3i(5, 1, 1), palette.id_of(&"window_glow"))
	grid.set_voxel(Vector3i(9, 1, 1), palette.id_of(&"water"))
	return grid


## Compressed attributes halve vertex memory; a surface added without the flag falls back silently.
func test_every_surface_is_compressed() -> void:
	var mesh := VoxelMeshArrays.build_mesh(_mesh(_all_surfaces_grid()), null, null, null)
	assert_eq(mesh.get_surface_count(), 3, "opaque, emissive and water all exist")
	for surface in mesh.get_surface_count():
		var format := mesh.surface_get_format(surface)
		assert_ne(format & Mesh.ARRAY_FLAG_COMPRESS_ATTRIBUTES, 0, "surface %d" % surface)


## The shaders find each cube's cell and palette column from position and UV; quantization must
## stay far below half a voxel and keep every column
## (the shaders use int(UV.y + 0.5)). The surface spans a full 12.8 m region and
## one voxel uses column 250, because 16-bit error grows with the AABB and half floats lose
## integers only high up.
func test_compression_keeps_cells_and_palette_columns() -> void:
	var voxel_size := 0.05
	var far_palette := VoxelPalette.new()
	far_palette.add(palette.get_def(palette.id_of(&"bark")))
	far_palette.color_ids = PackedInt32Array([0, 250])
	var far_grid := VoxelGrid.new()
	far_grid.set_voxel(Vector3i(31, 31, 31), 1)
	var far_part := VoxelMesher.build_chunk_arrays(far_grid, far_palette, Vector3i.ZERO, voxel_size)
	var parts: Array[Dictionary] = [_mesh(_all_surfaces_grid()), far_part]
	var source := VoxelMeshArrays.merge_arrays(
		parts, PackedVector3Array([Vector3.ZERO, Vector3(11.2, 3.0, 11.2)])
	)
	var mesh := VoxelMeshArrays.build_mesh(source, null, null, null)
	assert_eq(mesh.get_surface_count(), 3)
	var inputs: Array = [source.opaque, source.emissive, source.water]
	var max_position_error := 0.0
	var max_column := 0
	for surface in mesh.get_surface_count():
		var before: Array = inputs[surface]
		var after := mesh.surface_get_arrays(surface)
		var positions: PackedVector3Array = before[Mesh.ARRAY_VERTEX]
		var normals: PackedVector3Array = before[Mesh.ARRAY_NORMAL]
		var uvs: PackedVector2Array = before[Mesh.ARRAY_TEX_UV]
		var new_positions: PackedVector3Array = after[Mesh.ARRAY_VERTEX]
		var new_normals: PackedVector3Array = after[Mesh.ARRAY_NORMAL]
		var new_uvs: PackedVector2Array = after[Mesh.ARRAY_TEX_UV]
		assert_eq(new_positions.size(), positions.size())
		for index in positions.size():
			var error := new_positions[index].distance_to(positions[index])
			max_position_error = maxf(max_position_error, error)
			max_column = maxi(max_column, floori(uvs[index].y + 0.5))
			assert_lt(error, 0.01 * voxel_size)
			assert_lt(new_normals[index].distance_to(normals[index]), 0.01)
			assert_lt(absf(new_uvs[index].x - uvs[index].x), 0.01)
			assert_eq(floori(new_uvs[index].y + 0.5), floori(uvs[index].y + 0.5))
	assert_gte(max_column, 250, "a high palette column is covered")
	gut.p("max position error %s m" % max_position_error)


## The colour8 terrain variant carries the palette column in COLOR.a; 255 must survive 8 bits.
func test_perf_17_4() -> void:
	assert_eq(roundi(TerrainAttributes.encode(0.5, 255).a * 255.0), 255)


func test_perf_17_5() -> void:
	assert_eq(TerrainAttributes.convert([]), [])


func test_color8_mesh_has_no_uv_stream_and_keeps_columns() -> void:
	var source := _color8_source()
	var converted := TerrainAttributes.convert_all(source)
	var mesh := VoxelMeshArrays.build_mesh(converted, null, null, null)
	assert_eq(mesh.get_surface_count(), 3)
	for surface in mesh.get_surface_count():
		assert_eq(mesh.surface_get_format(surface) & Mesh.ARRAY_FORMAT_TEX_UV, 0, "no UV stream")
	var reference := VoxelMeshArrays.build_mesh(source, null, null, null)
	for surface in mesh.get_surface_count():
		var after := mesh.surface_get_arrays(surface)
		var before := reference.surface_get_arrays(surface)
		var colors: PackedColorArray = after[Mesh.ARRAY_COLOR]
		var old_colors: PackedColorArray = before[Mesh.ARRAY_COLOR]
		var uvs: PackedVector2Array = before[Mesh.ARRAY_TEX_UV]
		for index in colors.size():
			assert_eq(roundi(colors[index].a * 255.0), roundi(uvs[index].y))
			assert_almost_eq(colors[index].r, old_colors[index].r, 0.005)


func test_color8_recovers_edge_columns() -> void:
	for column in [1, 127, 128, 255]:
		assert_eq(roundi(TerrainAttributes.encode(0.3, column).a * 255.0), column)


func test_color8_surface_is_smaller_than_the_reference() -> void:
	var source := _color8_source()
	var converted := TerrainAttributes.convert_all(source)
	assert_lt(_array_bytes(converted), _array_bytes(source))


func _array_bytes(surfaces: Dictionary) -> int:
	var total := 0
	for surface: Array in surfaces.values():
		if surface.is_empty():
			continue
		var count := (surface[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
		total += count * 12 + count * 12 + count * 16
		if surface[Mesh.ARRAY_TEX_UV] != null:
			total += count * 8
	return total


func _color8_source() -> Dictionary:
	var far_palette := DefaultPalette.build()
	far_palette.color_ids = PackedInt32Array([0, 250])
	var far_grid := VoxelGrid.new()
	far_grid.set_voxel(Vector3i(1, 1, 1), 1)
	var far_part := VoxelMesher.build_chunk_arrays(far_grid, far_palette, Vector3i.ZERO, 0.05)
	var parts: Array[Dictionary] = [_mesh(_all_surfaces_grid()), far_part]
	return VoxelMeshArrays.merge_arrays(parts, PackedVector3Array([Vector3.ZERO, Vector3(5, 0, 5)]))


func test_column_bounds_include_hidden_and_skip_air() -> void:
	var grid := VoxelGrid.new()
	grid.set_voxel(Vector3i(0, 0, 0), palette.id_of(&"brick"))
	grid.set_voxel(Vector3i(0, 3, 0), palette.id_of(&"brick"))
	grid.set_voxel(Vector3i(1, 4, 0), palette.id_of(&"hidden"))
	var bounds := VoxelMesher.build_column_bounds(grid.get_chunk(Vector3i.ZERO))
	assert_eq(bounds.slice(0, 5), PackedByteArray([0, 3, 4, 4, 255]))
	var reference := VoxelMesher.build_chunk_arrays_gdscript(grid, palette, Vector3i.ZERO, 0.05)
	assert_eq_deep(reference, _mesh(grid))


func test_empty_reference_chunk_has_no_surfaces() -> void:
	var grid := VoxelGrid.new()
	var arrays := VoxelMesher.build_chunk_arrays_gdscript(grid, palette, Vector3i.ZERO, 0.05)
	for surface: Array in arrays.values():
		assert_true(surface.is_empty())
