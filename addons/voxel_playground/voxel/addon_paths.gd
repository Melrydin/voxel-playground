class_name AddonPaths
## Path constants of the addon. preload() needs string literals, so every preload spells out
## res://addons/voxel_playground/... and the folder name is fixed for host projects (they copy
## this folder under exactly this name). Dynamic paths (folder scans, cache keys) go through
## these constants instead.

const ROOT := "res://addons/voxel_playground"
const VOXEL := ROOT + "/voxel"
const WORLD := ROOT + "/world"
