@tool
class_name GenerationStats
## The numbers the overlay and the log show after a world build: drawn cubes, meshes,
## placements and triangles.


static func count_into(
	stats: Dictionary, meshes: Dictionary[Vector3i, ArrayMesh], plan: DioramaGenerator.WorldPlan
) -> void:
	stats.voxels = _count_chunk_voxels(meshes)
	stats.asset_voxels = _count_asset_voxels(plan)
	stats.cubes = stats.voxels + stats.asset_voxels
	stats.terrain_meshes = meshes.size()
	stats.placements = plan.placements.size()
	stats.triangles = count_triangles(meshes)


static func _count_chunk_voxels(meshes: Dictionary[Vector3i, ArrayMesh]) -> int:
	var total := 0
	for mesh: ArrayMesh in meshes.values():
		total += mesh.get_meta(DioramaGenerator.VOXEL_COUNT_META, 0)
	return total


static func _count_asset_voxels(plan: DioramaGenerator.WorldPlan) -> int:
	var per_asset: Dictionary[StringName, int] = {}
	var total := 0
	for placement in plan.placements:
		if not per_asset.has(placement.asset):
			var asset := plan.assets[placement.asset]
			per_asset[placement.asset] = asset.grid.drawn_voxel_count(asset.palette)
		total += per_asset[placement.asset]
	return total


static func count_triangles(meshes: Dictionary[Vector3i, ArrayMesh]) -> int:
	var total := 0
	for mesh: ArrayMesh in meshes.values():
		for surface in mesh.get_surface_count():
			total += mesh.surface_get_array_index_len(surface) / 3
	return total
