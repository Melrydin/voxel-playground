@tool
class_name FlowMap
## The river's current as a small texture over the whole map, for the water shader: RG is the
## flow direction mapped from -1..1 to 0..1, B the speed (1 on the axis, slower at the banks,
## 0 where the water stands), A the foam at the banks and around stones.

## Voxels per texel.
const CELL := 4
const BANK_SPEED := 0.3
## Voxels from the bank over which foam fades in.
const BANK_FOAM := 8.0
## Voxels around a stone centre that foam fully, then fade out over the same distance again.
const STONE_FOAM := 4.0
const STILL := Color(0.5, 0.5, 0.0, 0.0)


static func cell_for(map_size: int) -> int:
	return maxi(CELL, ceili(map_size / 1024.0))


static func build(layout: OverworldLayout, params: OverworldParams) -> Image:
	var size := ceili(float(params.map_size) / cell_for(params.map_size))
	var step := float(params.map_size) / size
	var image := Image.create_empty(size, size, false, Image.FORMAT_RGBA8)
	image.fill(STILL)
	var stones := layout.river_stones()
	for texel_z in size:
		_paint_row(image, layout, texel_z, step, stones)
	return image


static func _paint_row(
	image: Image, layout: OverworldLayout, texel_z: int, step: float, stones: Array[Vector2i]
) -> void:
	var z := floori((texel_z + 0.5) * step)
	var center := layout.river_center(z)
	# Paint past the bank so bilinear filtering doesn't blend it with still water.
	var reach := layout.params.river_width / 2.0 + 2.0 * step
	var first := maxi(0, floori((center - reach) / step - 0.5))
	var last := mini(image.get_width() - 1, ceili((center + reach) / step - 0.5))
	var direction := _downstream(layout, z, roundi(step))
	var nearby := stones.filter(
		func(stone: Vector2i) -> bool: return abs(stone.y - z) < 2 * STONE_FOAM
	)
	for texel_x in range(first, last + 1):
		var x := floori((texel_x + 0.5) * step)
		if absf(x - center) <= reach:
			image.set_pixel(
				texel_x,
				texel_z,
				_river_texel(layout, layout.params, direction, Vector2i(x, z), nearby)
			)


## Unit vector along the river axis towards the front edge (+z).
static func _downstream(layout: OverworldLayout, z: int, step: int) -> Vector2:
	var slope := (layout.river_center(z + step) - layout.river_center(z - step)) / (2.0 * step)
	return Vector2(slope, 1.0).normalized()


static func _river_texel(
	layout: OverworldLayout,
	params: OverworldParams,
	direction: Vector2,
	cell: Vector2i,
	stones: Array[Vector2i]
) -> Color:
	var half := params.river_width / 2.0
	var across := minf(absf(layout.river_offset(cell.x, cell.y)) / half, 1.0)
	var speed := lerpf(1.0, BANK_SPEED, across * across)
	var foam := clampf((across * half - (half - BANK_FOAM)) / BANK_FOAM, 0.0, 1.0)
	for stone in stones:
		var distance := Vector2(cell - stone).length()
		foam = maxf(foam, clampf(2.0 - distance / STONE_FOAM, 0.0, 1.0))
	var flow := direction * 0.5 + Vector2(0.5, 0.5)
	return Color(flow.x, flow.y, speed, foam)
