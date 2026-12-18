@tool
class_name RegionBuild
## Builds one square region of a world alone, safe on a worker thread: its own blueprint, a
## region-local grid one column wider on every side (so border faces and AO see their
## neighbours), meshed and dropped again. Callers pass a palette and dictionaries no other
## thread touches.

const SURFACES: Array[String] = ["opaque", "emissive", "water"]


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


static func _mesh_terrain(
	params: WorldParams, grid: VoxelGrid, palette: VoxelPalette, key: Vector3i, own: Array[Vector3i]
) -> Dictionary:
	var terrain := RegionMeshing.mesh_region(
		grid, palette, key, own, params.terrain_region_chunks, params.voxel_size
	)
	if params.streaming:
		return TerrainAttributes.convert_all(terrain)
	return terrain


static func _record_metrics(result: RegionResult, started: int, built: int) -> void:
	var meshed := Time.get_ticks_usec()
	result.metrics = describe_metrics(result.terrain)
	result.metrics.columns_ms = (built - started) / 1000.0
	result.metrics.meshing_ms = (meshed - built) / 1000.0


## Quads, directions and payload bytes of merged terrain arrays; the base of every metrics
## record and of their summary. An empty terrain gives the zeroed report.
static func describe_metrics(terrain: Dictionary) -> Dictionary:
	var report := _empty_metrics()
	var directions := PackedInt32Array([0, 0, 0, 0, 0, 0])
	for surface: String in SURFACES:
		var arrays: Array = terrain.get(surface, [])
		if arrays.is_empty():
			continue
		var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		var counts: Array = report.directions_by_surface[surface]
		for index in range(0, normals.size(), 4):
			counts[_direction(normals[index])] += 1
		for axis in directions.size():
			directions[axis] += counts[axis]
		var count := normals.size() >> 2
		report.surfaces[surface] = count
		report.quad_count += count
		report.array_bytes += _payload_bytes(arrays)
	report.directions = directions
	return report


static func _empty_metrics() -> Dictionary:
	var by_surface := {}
	for surface: String in SURFACES:
		by_surface[surface] = [0, 0, 0, 0, 0, 0]
	return {
		"quad_count": 0,
		"array_bytes": 0,
		"surfaces": {"opaque": 0, "emissive": 0, "water": 0},
		"directions_by_surface": by_surface,
	}


## VoxelMesher.FACES order: +X, -X, +Y, -Y, +Z, -Z.
static func _direction(normal: Vector3) -> int:
	if normal.x != 0.0:
		return int(normal.x < 0.0)
	if normal.y != 0.0:
		return 2 + int(normal.y < 0.0)
	return 4 + int(normal.z < 0.0)


## Uncompressed arrays handed to the main thread, before Godot packs the GPU mesh.
static func _payload_bytes(arrays: Array) -> int:
	var uvs: PackedVector2Array = (
		arrays[Mesh.ARRAY_TEX_UV] if arrays[Mesh.ARRAY_TEX_UV] != null else PackedVector2Array()
	)
	return (
		arrays[Mesh.ARRAY_VERTEX].size() * 12
		+ arrays[Mesh.ARRAY_NORMAL].size() * 12
		+ arrays[Mesh.ARRAY_COLOR].size() * 16
		+ uvs.size() * 8
		+ arrays[Mesh.ARRAY_INDEX].size() * 4
	)


## The grid's chunks that belong to the region, without the borrowed border columns.
static func own_chunks(grid: VoxelGrid, region: Vector3i, region_chunks: int) -> Array[Vector3i]:
	var own: Array[Vector3i] = []
	for chunk in grid.chunk_keys():
		if RegionMeshing.region_of(chunk, region_chunks) == region:
			own.append(chunk)
	return own
