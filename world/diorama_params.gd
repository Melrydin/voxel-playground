@tool
class_name DioramaParams
extends Resource
## Every knob of the diorama. All sizes are in voxels; voxel_size only scales the display.

@export var world_seed: int = 1
@export var voxel_size: float = 0.05
@export var island_size: int = 960
@export var ground_y: int = 40
@export var edge_thickness: int = 2
@export_range(0.0, 1.0) var grass_tuft_density: float = 0.04
@export_range(0.0, 1.0) var flower_density: float = 0.004
@export var bush_count: int = 30
@export var pine_spacing: int = 38
@export var birch_count: int = 2
@export var oak_count: int = 6
## Asset instances are grouped into square tiles of this many voxels, so the camera can skip
## tiles outside the view and swap far tiles to the half-resolution copies.
@export var asset_tile_size: int = 240
## Metres from the camera beyond which a tile shows the half-resolution copies.
@export var lod_distance: float = 112.0
## How far the forest edge wanders, as a fraction of the island size.
@export_range(0.0, 0.5) var forest_edge_noise: float = 0.15


func cache_key() -> String:
	var values := {}
	for property in get_property_list():
		if property.usage & PROPERTY_USAGE_SCRIPT_VARIABLE:
			values[property.name] = get(property.name)
	return "%x" % hash(var_to_str(values))
