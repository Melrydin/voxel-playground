@tool
class_name VoxelAsset
extends RefCounted
## One stored voxel object. The pivot is the voxel corner that lands on the placement point.

var name: StringName
var grid: VoxelGrid = VoxelGrid.new()
var pivot: Vector3i = Vector3i.ZERO
## The palette the grid's ids refer to. Loaded assets get their own small palette, so no
## voxel needs remapping; the material definitions are shared with the world palette.
var palette: VoxelPalette
## Set when loaded from a file, whose header already holds the bounds.
var stored_bounds: AABB
var has_stored_bounds := false
## The file it was loaded from, which keys its mesh cache; empty for one built in memory.
var source_path := ""


func bounds() -> AABB:
	return stored_bounds if has_stored_bounds else grid.bounds()
