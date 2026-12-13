extends GutTest
## One candidate spot per grid cell, decided by the cell alone, so any area of the map can
## ask for its candidates without walking the rest.


func test_spot_stays_in_jitter() -> void:
	var grid := ScatterGrid.new(1, 21, 60, 20)
	for z in range(-3, 4):
		for x in range(-3, 4):
			var cell := Vector2i(x, z)
			var offset := grid.spot(cell) - (cell * 60 + Vector2i(30, 30))
			assert_true(absi(offset.x) <= 20 and absi(offset.y) <= 20, str(offset))


func test_spot_and_priority_are_stable() -> void:
	var grid := ScatterGrid.new(1, 21, 60, 20)
	var again := ScatterGrid.new(1, 21, 60, 20)
	assert_eq(grid.spot(Vector2i(4, 7)), again.spot(Vector2i(4, 7)))
	assert_eq(grid.priority(Vector2i(4, 7)), again.priority(Vector2i(4, 7)))


func test_cells_in_covers_area() -> void:
	var grid := ScatterGrid.new(3, 21, 50, 16)
	var area := Rect2i(120, 40, 200, 90)
	var found := grid.cells_in(area)
	for z in range(-2, 12):
		for x in range(-2, 12):
			var cell := Vector2i(x, z)
			assert_eq(found.has(cell), area.has_point(grid.spot(cell)), str(cell))
