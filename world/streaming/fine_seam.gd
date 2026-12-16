@tool
class_name FineSeam
extends RefCounted
## Joins the voxel mesh of a finest-level tile to level-1 step neighbours. The side faces the voxel
## mesh draws towards the real neighbour columns are dropped from the border plane and replaced by
## vertical bands between the tile's own column tops and the neighbour's flat steps, so exactly one
## face covers each part of the plane.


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
	var kept := terrain.duplicate()
	for direction in plan.coarser:
		var border := _make_border(params, palette, area, direction, plan.lower)
		border.ground = ground
		border.water = water
		_fill_columns(border, sampler, area)
		for surface_name: String in kept:
			kept[surface_name] = _strip(kept[surface_name], border, area)
		TerrainSeam.sample_coarse(border, sampler, area, 2)
		TerrainSeam.add_bands(border)
	return _merge_all(params, kept, ground, water)


static func _merge_all(
	params: OverworldParams,
	kept: Dictionary,
	ground: VoxelMeshArrays.SurfaceBuilder,
	water: VoxelMeshArrays.SurfaceBuilder
) -> Dictionary:
	var bands := {"opaque": ground.to_arrays(), "emissive": [], "water": water.to_arrays()}
	if params.uses_color8_terrain():
		bands = TerrainAttributes.convert_all(bands)
	var merged := {}
	for surface_name: String in kept:
		merged[surface_name] = _merge(kept[surface_name], bands.get(surface_name, []))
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


## Per voxel column the top of the tile's last column, as flat segments.
static func _fill_columns(border: TerrainSeam.Border, sampler: FarSurface, area: Rect2i) -> void:
	var direction := border.direction
	var along_x := direction.y != 0
	var start := area.position.x if along_x else area.position.y
	var positive := direction.x > 0 or direction.y > 0
	var plane := _plane_voxels(area, direction)
	var inside := plane - 1 if positive else plane
	for index in border.along.size() - 1:
		border.cell_columns.append(_sample(sampler, inside, start + index, along_x))


## `arrays` without the triangles of faces that lie in the border plane, face the neighbour and end
## at or below the terrain top of every column they span; the band replaces those. Faces above the
## top (flower and grass sides) stay.
static func _strip(arrays: Array, border: TerrainSeam.Border, area: Rect2i) -> Array:
	if arrays.is_empty():
		return arrays
	var along_z := border.direction.x != 0
	var plane := _plane_metres(border, area)
	var facing := Vector3(border.direction.x, 0, border.direction.y)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var kept := PackedInt32Array()
	for first in range(0, indices.size(), 3):
		var corners := PackedVector3Array()
		for corner in 3:
			corners.append(vertices[indices[first + corner]])
		var replaced := normals[indices[first]] == facing
		if not (replaced and _lies_below_top(corners, border, plane, along_z)):
			kept.append_array(indices.slice(first, first + 3))
	var stripped := arrays.duplicate()
	stripped[Mesh.ARRAY_INDEX] = kept
	return stripped


static func _plane_metres(border: TerrainSeam.Border, area: Rect2i) -> float:
	var origin := area.position.x if border.direction.x != 0 else area.position.y
	return (_plane_voxels(area, border.direction) - origin) * border.voxel_size


static func _lies_below_top(
	corners: PackedVector3Array, border: TerrainSeam.Border, plane: float, along_z: bool
) -> bool:
	var first := INF
	var last := -INF
	var highest := -INF
	for vertex in corners:
		if absf((vertex.x if along_z else vertex.z) - plane) >= 0.00001:
			return false
		var along := vertex.z if along_z else vertex.x
		first = minf(first, along)
		last = maxf(last, along)
		highest = maxf(highest, vertex.y)
	var voxel_size := border.voxel_size
	var count := border.cell_columns.size()
	for column in range(floori(first / voxel_size + 0.01), ceili(last / voxel_size - 0.01)):
		if column >= 0 and column < count:
			if highest > (border.cell_columns[column].x + 1) * voxel_size + 0.00001:
				return false
	return true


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
