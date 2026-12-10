extends GutTest


func test_trees_avoid_keepout() -> void:
	var params := DioramaParams.new()
	var keepout: Array[Rect2i] = [Rect2i(300, 300, 400, 200)]
	for tree in TreeBuilder.place(params, keepout):
		var position: Vector3i = tree.pos
		assert_false(keepout[0].grow(20).has_point(Vector2i(position.x, position.z)), str(tree))


func test_counts_and_inside_island() -> void:
	var params := DioramaParams.new()
	var trees := TreeBuilder.place(params, [] as Array[Rect2i])
	var counts := {&"deciduous": 0, &"pine": 0, &"bush": 0}
	for tree in trees:
		counts[tree.type] += 1
		var position: Vector3i = tree.pos
		assert_true(
			Rect2i(0, 0, params.island_size, params.island_size).has_point(
				Vector2i(position.x, position.z)
			)
		)
		assert_eq(position.y, params.ground_y)
	assert_eq(counts[&"deciduous"], params.deciduous_count)
	assert_eq(counts[&"pine"], params.pine_count)
	assert_eq(counts[&"bush"], params.bush_count)


func test_crowns_stay_on_island() -> void:
	var params := DioramaParams.new()
	for tree in TreeBuilder.place(params, [] as Array[Rect2i]):
		var position: Vector3i = tree.pos
		var reach := ceili(TreeBuilder.footprint_radius(tree.type) * tree.scale)
		assert_true(position.x >= reach and position.x < params.island_size - reach, str(tree))
		assert_true(position.z >= reach and position.z < params.island_size - reach, str(tree))


func test_deterministic() -> void:
	var params := DioramaParams.new()
	var first := var_to_str(TreeBuilder.place(params, [] as Array[Rect2i]))
	assert_eq(first, var_to_str(TreeBuilder.place(params, [] as Array[Rect2i])))


func test_build_deciduous_has_trunk_and_leaves() -> void:
	var grid := VoxelGrid.new()
	var palette := DefaultPalette.build()
	var trees: Array[Dictionary] = [
		{"type": &"deciduous", "pos": Vector3i(100, 40, 100), "scale": 1.0}
	]
	TreeBuilder.build(grid, palette, trees, 1)
	assert_eq(grid.get_voxel(Vector3i(100, 45, 100)), palette.id_of(&"bark"))
	var leaves := 0
	for key in grid.chunk_keys():
		leaves += grid.get_chunk(key).count(palette.id_of(&"leaves"))
	assert_gt(leaves, 1000)


func test_build_pine_is_tall() -> void:
	var grid := VoxelGrid.new()
	var palette := DefaultPalette.build()
	var trees: Array[Dictionary] = [{"type": &"pine", "pos": Vector3i(100, 40, 100), "scale": 1.0}]
	TreeBuilder.build(grid, palette, trees, 1)
	var highest := 0
	for y in range(40, 400):
		if grid.get_voxel(Vector3i(100, y, 100)) != 0:
			highest = y
	assert_gt(highest, 40 + 170, "crowns are shells, so look for the top of the column")
	var wide := false
	for y in range(40, 120):
		if grid.get_voxel(Vector3i(130, y, 100)) != 0:
			wide = true
	assert_true(wide, "lowest tier is wide")


## Pines frame the scene like ref1_insel.png; any pine in the open middle blocks the hall.
func test_pines_stay_at_back_or_sides() -> void:
	var params := DioramaParams.new()
	var size := params.island_size
	for tree in TreeBuilder.place(params, [] as Array[Rect2i]):
		if tree.type != &"pine":
			continue
		var position: Vector3i = tree.pos
		var at_back := position.z <= size / 3.0
		var at_side := position.x <= size * 0.15 or position.x >= size * 0.85
		assert_true(at_back or at_side, str(position))


## Crown shells are hollow; their inward faces were a third of all tree faces.
func test_crown_shell_has_no_faces_towards_its_hollow() -> void:
	var grid := VoxelGrid.new()
	var palette := DefaultPalette.build()
	var trees: Array[Dictionary] = [{"type": &"bush", "pos": Vector3i(100, 40, 100), "scale": 1.3}]
	TreeBuilder.build(grid, palette, trees, 1)
	var hidden := 0
	for key in grid.chunk_keys():
		hidden += grid.get_chunk(key).count(palette.id_of(&"hidden"))
	assert_gt(hidden, 100)


## Sealing must not open the underside of a pine tier: the filler draws nothing.
func test_pine_tier_underside_stays_visible() -> void:
	var grid := VoxelGrid.new()
	var palette := DefaultPalette.build()
	var trees: Array[Dictionary] = [{"type": &"pine", "pos": Vector3i(100, 40, 100), "scale": 1.0}]
	TreeBuilder.build(grid, palette, trees, 1)
	var hidden := palette.id_of(&"hidden")
	for x in range(80, 121):
		var lowest := 0
		for y in range(40, 120):
			lowest = grid.get_voxel(Vector3i(x, y, 112))
			if lowest != 0:
				break
		assert_ne(lowest, hidden, "column %d shows the filler from below" % x)
