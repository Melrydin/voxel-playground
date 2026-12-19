@tool
class_name WorldParams
extends Resource
## The knobs every world shares; each world type adds its own and says how it is built.
## All sizes are in voxels; voxel_size only scales the display.
##
## The host map contract: a map is a WorldParams subclass that implements world_size(),
## create_blueprint() (returning its own WorldBlueprint subclass) and cache_suffix(); the base
## class asserts on the first two. The blueprint's build_terrain() never depends on the
## placements. The terrain cache key hashes this script and every .gd in its folder tree, so
## editing map code invalidates cached terrain (WorldGenerator.host_code_sources()).

@export var still_assets: Array[StringName] = []
@export var full_shadow_assets: Array[StringName] = []
@export var leafless_variants: Dictionary[StringName, StringName] = {}
## Width in metres of the central placement plan for streaming. Zero includes the whole world.
@export var initial_placement_size := 0.0
@export var world_seed: int = 1
@export var voxel_size: float = 0.05
@export var ground_y: int = 40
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
## Streamed terrain stores its palette column in COLOR.a and omits the UV stream.
@export var streaming: bool = false
## Metres around the camera's focus in which a streaming world keeps its regions.
@export var view_radius: float = 60.0
## Path to a VoxelPalette resource (.tres) whose material names the asset packs use; empty
## builds the world default. `.vxa` files store materials by name, so only the names must match.
@export var palette_path: String = ""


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


## The world's palette: the resource at palette_path, or the world default when empty or broken.
## The name index is built here, on the calling thread, so worker threads only read it.
func palette() -> VoxelPalette:
	if palette_path.is_empty():
		return build_default_palette()
	var loaded: Resource = ResourceLoader.load(palette_path)
	if not loaded is VoxelPalette:
		VoxelLog.error("palette_path is not a VoxelPalette: %s" % palette_path, "Generator")
		return build_default_palette()
	var palette := loaded as VoxelPalette
	palette.index_names()
	return palette


func cache_key() -> String:
	var values := {"world": cache_suffix()}
	for property in get_property_list():
		if property.usage & PROPERTY_USAGE_SCRIPT_VARIABLE:
			values[property.name] = get(property.name)
	return "%x" % hash(var_to_str(values))


func build_default_palette() -> VoxelPalette:
	return VoxelPalette.build_default()
