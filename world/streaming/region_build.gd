@tool
class_name RegionBuild
## Builds one square region of a world alone, safe on a worker thread: its own blueprint, a
## region-local grid one column wider on every side (so border faces and AO see their
## neighbours), meshed and dropped again. Callers pass a palette and dictionaries no other
## thread touches.


static func build(
	params: WorldParams,
	palette: VoxelPalette,
	footprints: Dictionary[StringName, int],
	bounds: Dictionary[StringName, Rect2i],
	region: Vector2i
) -> RegionResult:
	var size := params.terrain_region_chunks * VoxelGrid.CHUNK_SIZE
	var area := Rect2i(region * size, Vector2i(size, size))
	var blueprint := params.create_blueprint()
	var grid := VoxelGrid.new()
	blueprint.build_terrain_region(grid, palette, area.grow(1))
	var key := Vector3i(region.x, 0, region.y)
	var own := own_chunks(grid, key, params.terrain_region_chunks)
	var result := RegionResult.new()
	result.region = region
	result.terrain = DioramaGenerator.mesh_region(
		grid, palette, key, own, params.terrain_region_chunks, params.voxel_size
	)
	if params.terrain_lod_distance > 0.0:
		result.terrain_far = _mesh_far(grid, palette, area, params)
	for chunk in own:
		result.voxel_count += grid.chunk_voxel_count(chunk)
	if not footprints.is_empty():
		result.placements = blueprint.place_assets_in(footprints, bounds, area)
	return result


## The region at half resolution. Its origin is the region's corner, so the fine border columns
## fall into coarse cells below the solid threshold and drop out, leaving the border walls.
static func _mesh_far(
	grid: VoxelGrid, palette: VoxelPalette, area: Rect2i, params: WorldParams
) -> Dictionary:
	var asset := VoxelAsset.new()
	asset.grid = grid
	asset.palette = palette
	asset.pivot = Vector3i(area.position.x, 0, area.position.y)
	var coarse := VoxelDownsampler.downsample(asset)
	return DioramaGenerator.mesh_region(
		coarse.grid,
		palette,
		Vector3i.ZERO,
		coarse.grid.chunk_keys(),
		params.terrain_region_chunks,
		params.voxel_size * 2.0
	)


## The grid's chunks that belong to the region, without the borrowed border columns.
static func own_chunks(grid: VoxelGrid, region: Vector3i, region_chunks: int) -> Array[Vector3i]:
	var own: Array[Vector3i] = []
	for chunk in grid.chunk_keys():
		if DioramaGenerator.region_of(chunk, region_chunks) == region:
			own.append(chunk)
	return own
