@tool
class_name FineSeam
extends RefCounted
## Joins the voxel mesh of a finest-level tile to level-1 step neighbours. The voxel mesh cannot be
## changed, so vertical bands are added in the border plane between its lowest exposed edge, which
## is the lower of its own and the neighbour's real column top, and the neighbour's flat step.


## Returns `terrain` with the bands of every coarser side of `plan` merged in.
static func join(
	params: OverworldParams,
	palette: VoxelPalette,
	area: Rect2i,
	plan: TerrainSeam.Plan,
	terrain: Dictionary
) -> Dictionary:
	if plan == null or plan.coarser.is_empty() or not area.has_area():
		return terrain
	var sampler := FarSurface.new(params, palette, area.grow(2))
	var ground := VoxelMeshArrays.SurfaceBuilder.new()
	var water := VoxelMeshArrays.SurfaceBuilder.new()
	for direction in plan.coarser:
		var border := _make_border(params, palette, area, direction, plan.lower)
		border.ground = ground
		border.water = water
		_fill_columns(border, sampler, area)
		TerrainSeam.sample_coarse(border, sampler, area, 2)
		TerrainSeam.add_bands(border)
	var bands := {"opaque": ground.to_arrays(), "emissive": [], "water": water.to_arrays()}
	if params.uses_color8_terrain():
		bands = TerrainAttributes.convert_all(bands)
	var merged := {}
	for surface_name: String in terrain:
		merged[surface_name] = _merge(terrain[surface_name], bands.get(surface_name, []))
	return merged


static func _make_border(
	params: OverworldParams,
	palette: VoxelPalette,
	area: Rect2i,
	direction: Vector2i,
	lower_cover: bool
) -> TerrainSeam.Border:
	var border := TerrainSeam.Border.new()
	border.direction = direction
	border.coarse_steps = true
	border.voxel_size = params.voxel_size
	border.cover_depth = 1.0
	border.lower = lower_cover
	border.liquids.resize(palette.materials.size() + 1)
	border.uvs.resize(palette.materials.size() + 1)
	for id in range(1, border.uvs.size()):
		var material := palette.get_def(id)
		border.uvs[id] = Vector2(material.variation, palette.color_id_of(id))
		border.liquids[id] = int(material.liquid)
	var along_x := direction.y != 0
	var length := area.size.x if along_x else area.size.y
	border.plane = (
		(area.size.x if direction.x > 0 else (area.size.y if direction.y > 0 else 0))
		* params.voxel_size
	)
	for index in length + 1:
		border.along.append(index * params.voxel_size)
	return border


## Per voxel column the lower of the tile's last column and its real neighbour, as flat segments.
static func _fill_columns(border: TerrainSeam.Border, sampler: FarSurface, area: Rect2i) -> void:
	var direction := border.direction
	var along_x := direction.y != 0
	var start := area.position.x if along_x else area.position.y
	var positive := direction.x > 0 or direction.y > 0
	var plane := _plane_voxels(area, direction)
	var inside := plane - 1 if positive else plane
	var outside := plane if positive else plane - 1
	for index in border.along.size() - 1:
		var own := _sample(sampler, inside, start + index, along_x)
		var other := _sample(sampler, outside, start + index, along_x)
		border.cell_columns.append(other if other.y != 0 and other.x < own.x else own)


static func _plane_voxels(area: Rect2i, direction: Vector2i) -> int:
	match direction:
		Vector2i.RIGHT:
			return area.end.x
		Vector2i.LEFT:
			return area.position.x
		Vector2i.DOWN:
			return area.end.y
	return area.position.y


static func _sample(sampler: FarSurface, plane: int, along: int, along_x: bool) -> Vector2i:
	var last := sampler.get_map_size() - 1
	var point := Vector2i(along, plane) if along_x else Vector2i(plane, along)
	return sampler.sample_column(clampi(point.x, 0, last), clampi(point.y, 0, last))


static func _merge(base: Array, extra: Array) -> Array:
	if extra.is_empty():
		return base
	if base.is_empty():
		return extra
	var merged := base.duplicate()
	var first: int = base[Mesh.ARRAY_VERTEX].size()
	for slot in [Mesh.ARRAY_VERTEX, Mesh.ARRAY_NORMAL, Mesh.ARRAY_COLOR, Mesh.ARRAY_TEX_UV]:
		if base[slot] != null:
			merged[slot] = base[slot] + extra[slot]
	var indices: PackedInt32Array = base[Mesh.ARRAY_INDEX].duplicate()
	for index: int in extra[Mesh.ARRAY_INDEX]:
		indices.append(index + first)
	merged[Mesh.ARRAY_INDEX] = indices
	return merged
