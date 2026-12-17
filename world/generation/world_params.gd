@tool
class_name WorldParams
extends Resource
## The knobs every world shares; each world type adds its own and says how it is built.
## All sizes are in voxels; voxel_size only scales the display.

@export var world_seed: int = 1
@export var voxel_size: float = 0.05
@export var ground_y: int = 40
@export_range(0.0, 1.0) var grass_tuft_density: float = 0.04
@export_range(0.0, 1.0) var flower_density: float = 0.004
## Asset instances are grouped into square tiles of this many voxels, so the camera can skip
## tiles outside the view and swap far tiles to the half-resolution copies.
@export var asset_tile_size: int = 240
## Terrain chunks along one side of a region; each region is drawn as one mesh.
@export var terrain_region_chunks: int = 8
## Metres from the camera beyond which a tile shows the half-resolution copies.
@export var lod_distance: float = 70.0
## Metres from the camera to a region within which its streamed terrain casts shadows; 0 casts none.
@export var terrain_shadow_distance: float = 30.0
## Metres the crown of a 5 m tree sways in the wind; 0 keeps every asset still.
@export var wind_sway: float = 0.0
## Build only the regions around the camera, on worker threads and without a terrain cache.
@export var streaming: bool = false
## Metres around the camera's focus in which a streaming world keeps its regions.
@export var view_radius: float = 60.0
## Streamed terrain carries its palette column in COLOR.a and has no UV stream (4 bytes less per
## vertex); false keeps the UV stream, for comparisons.
@export var terrain_color8: bool = true
## Highest detail level (1..5) of the experimental terrain rings, which plan coarser distant tiles;
## 0 keeps the regular streamer alone.
@export_range(0, 5) var terrain_rings: int = 0
## Pad each terrain chunk from its 27 neighbours inside the native mesher; without the library
## (or its neighbour method) the GDScript padding runs instead.
@export var native_padding: bool = true


## Only streamed terrain has a colour8 form; other worlds keep the reference vertex format.
func uses_color8_terrain() -> bool:
	return terrain_color8 and streaming


## Voxels along one side of the square world; every world type must say.
func world_size() -> int:
	assert(false, "%s must implement world_size()" % get_script().resource_path)
	return 0


## How the world is laid out; every world type must say.
func create_blueprint() -> WorldBlueprint:
	assert(false, "%s must implement create_blueprint()" % get_script().resource_path)
	return null


## Appended to the terrain cache root, so each world type keeps its own cache.
func cache_suffix() -> String:
	return ""


func cache_key() -> String:
	var values := {"world": cache_suffix()}
	for property in get_property_list():
		if property.usage & PROPERTY_USAGE_SCRIPT_VARIABLE:
			values[property.name] = get(property.name)
	return "%x" % hash(var_to_str(values))
