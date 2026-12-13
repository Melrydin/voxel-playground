extends GutTest
## The water shader reads the river's current from this map: direction in RG, speed in B,
## foam in A. Wrong values show as water flowing uphill or puddles streaming.

var params: OverworldParams
var layout: OverworldLayout
var image: Image


func before_all() -> void:
	params = OverworldParams.new()
	layout = OverworldLayout.new(params)
	image = FlowMap.build(layout, params)


func _texel(x: int, z: int) -> Color:
	return image.get_pixel(x / FlowMap.CELL, z / FlowMap.CELL)


func test_image_size() -> void:
	assert_eq(image.get_width(), params.map_size / FlowMap.CELL)
	assert_eq(image.get_height(), params.map_size / FlowMap.CELL)


func test_flow_points_downstream_on_the_river() -> void:
	for z in range(100, params.map_size - 100, 211):
		var texel := _texel(roundi(layout.river_center(z)), z)
		var direction := Vector2(texel.r, texel.g) * 2.0 - Vector2.ONE
		assert_gt(direction.y, 0.8, "towards the front at z %d" % z)
		assert_gt(texel.b, 0.9, "fastest in the middle at z %d" % z)


func test_no_flow_off_the_river() -> void:
	var cabin := layout.cabin_position()
	var texel := _texel(cabin.x, cabin.z)
	assert_eq(texel.b, 0.0)
	assert_almost_eq(texel.r, 0.5, 0.01)
	assert_almost_eq(texel.g, 0.5, 0.01)
	var puddle := layout.puddle_centres()[0]
	assert_eq(_texel(puddle.x, puddle.y).b, 0.0, "puddles stand still")


func test_foam_at_stones_and_banks() -> void:
	for stone in layout.river_stones():
		assert_gt(_texel(stone.x, stone.y).a, 0.9, str(stone))
	var z := params.map_size / 2
	var bank := roundi(layout.river_center(z) + params.river_width / 2.0 - 2)
	assert_gt(_texel(bank, z).a, 0.5, "foam along the bank")
	var middle := _texel(roundi(layout.river_center(z)), z)
	assert_lt(middle.a, 0.5, "calm in the middle, unless a stone sits there")


func test_overworld_params_describe_the_overworld() -> void:
	var blueprint := params.create_blueprint()
	assert_true(blueprint is OverworldBlueprint)
	assert_not_null(blueprint.flow_map())
	assert_null(DioramaParams.new().create_blueprint().flow_map(), "the diorama has no water")


## Linear filtering blends the outermost river voxels with the texels beside the river; if those
## were still water, the banks would show a strip of puddle-like sky tint.
func test_texels_just_past_the_bank_carry_bank_flow() -> void:
	for z in range(100, params.map_size - 100, 173):
		var outside := roundi(layout.river_center(z) + params.river_width / 2.0 + FlowMap.CELL - 1)
		var texel := _texel(outside, z)
		assert_gte(texel.b, FlowMap.BANK_SPEED - 0.01, "z %d" % z)
		assert_gt(texel.a, 0.9, "foam reaches the bank at z %d" % z)


func test_flow_image_stays_small_for_large_map() -> void:
	var large := OverworldParams.new()
	large.map_size = 20000
	assert_eq(FlowMap.cell_for(large.map_size), 20)
	var flow := FlowMap.build(OverworldLayout.new(large), large)
	assert_lte(flow.get_width(), 1024)
	assert_lte(flow.get_height(), 1024)
	assert_gt(flow.get_pixel(220, 500).b, 0.0, "the river still carries flow")
