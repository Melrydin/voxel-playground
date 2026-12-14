@tool
class_name RegionResult
extends RefCounted
## What a worker thread hands back for one region: its merged terrain arrays (as from
## VoxelMesher.merge_arrays), the assets standing in it and its drawn voxel count.

var region: Vector2i
var terrain: Dictionary = {}
## The same region at half resolution, empty when the world has no terrain LOD.
var terrain_far: Dictionary = {}
var placements: Array[AssetPlacement] = []
var voxel_count := 0
