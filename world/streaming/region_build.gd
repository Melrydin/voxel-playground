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
	region: Vector2i,
	measure: bool = false
) -> RegionResult:
	var size := params.terrain_region_chunks * VoxelGrid.CHUNK_SIZE
	var area := Rect2i(region * size, Vector2i(size, size))
	var blueprint := params.create_blueprint()
	var grid := VoxelGrid.new()
	var started := Time.get_ticks_usec() if measure else 0
	blueprint.build_terrain_region(grid, palette, area.grow(1))
	var built := Time.get_ticks_usec() if measure else 0
	var key := Vector3i(region.x, 0, region.y)
	var own := own_chunks(grid, key, params.terrain_region_chunks)
	var result := RegionResult.new()
	result.region = region
	result.terrain = _mesh_terrain(params, grid, palette, key, own)
	if measure:
		_record_metrics(result, started, built)
	for chunk in own:
		result.voxel_count += grid.chunk_voxel_count(chunk)
	if not footprints.is_empty():
		result.placements = blueprint.place_assets_in(footprints, bounds, area)
	return result


static func place_assets(
	params: WorldParams,
	footprints: Dictionary[StringName, int],
	bounds: Dictionary[StringName, Rect2i],
	region: Vector2i
) -> Array[AssetPlacement]:
	if footprints.is_empty():
		return []
	var size := params.terrain_region_chunks * VoxelGrid.CHUNK_SIZE
	return params.create_blueprint().place_assets_in(
		footprints, bounds, Rect2i(region * size, Vector2i(size, size))
	)


static func build_base_tile(
	params: WorldParams, palette: VoxelPalette, key: Vector3i
) -> RegionResult:
	var chunks := TerrainRings.BASE_TILE_VOXELS / VoxelGrid.CHUNK_SIZE
	if params.terrain_region_chunks != chunks:
		params = params.duplicate()
		params.terrain_region_chunks = chunks
	return build(params, palette, {}, {}, Vector2i(key.x, key.z))


static func _mesh_terrain(
	params: WorldParams, grid: VoxelGrid, palette: VoxelPalette, key: Vector3i, own: Array[Vector3i]
) -> Dictionary:
	var terrain := WorldGenerator.mesh_region(
		grid,
		palette,
		key,
		own,
		params.terrain_region_chunks,
		params.voxel_size,
		params.native_padding
	)
	if params.uses_color8_terrain():
		return TerrainAttributes.convert_all(terrain)
	return terrain


static func _record_metrics(result: RegionResult, started: int, built: int) -> void:
	var meshed := Time.get_ticks_usec()
	result.metrics = RegionMetrics.describe(result.terrain)
	result.metrics.columns_ms = (built - started) / 1000.0
	result.metrics.meshing_ms = (meshed - built) / 1000.0


## The grid's chunks that belong to the region, without the borrowed border columns.
static func own_chunks(grid: VoxelGrid, region: Vector3i, region_chunks: int) -> Array[Vector3i]:
	var own: Array[Vector3i] = []
	for chunk in grid.chunk_keys():
		if WorldGenerator.region_of(chunk, region_chunks) == region:
			own.append(chunk)
	return own
