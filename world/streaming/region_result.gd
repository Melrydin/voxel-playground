@tool
class_name RegionResult
extends RefCounted
## What a worker thread hands back for one region: its merged terrain arrays (as from
## VoxelMeshArrays.merge_arrays), the assets standing in it and its drawn voxel count.

var region: Vector2i
var terrain: Dictionary = {}
var placements: Array[AssetPlacement] = []
var voxel_count := 0
var metrics: Dictionary = {}
