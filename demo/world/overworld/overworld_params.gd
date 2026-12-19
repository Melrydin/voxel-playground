@tool
class_name OverworldParams
extends PlaygroundParams
## The ref3 overworld's own knobs: a 100 × 100 m meadow with a river, oaks and a path.

@export var map_size: int = 2000
## Voxels of forest along every edge, hiding where the map ends.
@export var forest_band: int = 220
## Where the river axis runs, as a fraction of the map width from the left.
@export_range(0.0, 1.0) var river_x: float = 0.22
@export var river_width: int = 80
## Voxels the river swings to either side of its axis.
@export var river_meander: int = 90
@export var oak_spacing: int = 150
@export var forest_oak_spacing: int = 65
@export var bush_count: int = 450
@export var puddle_count: int = 11
## Offset of the workshop from the cabin in X and Z voxels. Zero leaves the workshop out.
@export var factory_hall_offset := Vector2i.ZERO
## Offset of the sheep pen from the cabin in X and Z voxels. Zero leaves the pen out.
@export var sheep_pen_offset := Vector2i.ZERO


func _init() -> void:
	super()
	grass_tuft_density = 0.006
	wind_sway = 0.07
	streaming = true
	initial_placement_size = 100.0
	asset_tile_size = terrain_region_chunks * VoxelGrid.CHUNK_SIZE


func world_size() -> int:
	return map_size


func cache_suffix() -> String:
	return "_overworld_full"


func create_blueprint() -> WorldBlueprint:
	return OverworldBlueprint.new(self)
