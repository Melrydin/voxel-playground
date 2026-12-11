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


static func build(layout: OverworldLayout, params: OverworldParams) -> Image:
	var size := params.map_size / CELL
	var image := Image.create_empty(size, size, false, Image.FORMAT_RGBA8)
	image.fill(STILL)
	var stones := layout.river_stones()
	for texel_z in size:
		var z := texel_z * CELL + CELL / 2
		var direction := _downstream(layout, z)
		for texel_x in size:
			var x := texel_x * CELL + CELL / 2
			# Past the bank too: filtering would blend the bank voxels towards still water.
			if absf(layout.river_offset(x, z)) <= params.river_width / 2.0 + 2 * CELL:
				image.set_pixel(
					texel_x,
					texel_z,
					_river_texel(layout, params, direction, Vector2i(x, z), stones)
				)
	return image


## Unit vector along the river axis towards the front edge (+z).
static func _downstream(layout: OverworldLayout, z: int) -> Vector2:
	var slope := (layout.river_center(z + CELL) - layout.river_center(z - CELL)) / (2.0 * CELL)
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
