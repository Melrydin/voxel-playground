@tool
class_name DioramaParams
extends WorldParams
## The ref1 island's own knobs, on top of those every world shares.

@export var island_size: int = 960
@export var edge_thickness: int = 2
@export var bush_count: int = 30
@export var pine_spacing: int = 41
@export var birch_count: int = 2
@export var oak_count: int = 6
## How far the forest edge wanders, as a fraction of the island size.
@export_range(0.0, 0.5) var forest_edge_noise: float = 0.15


func world_size() -> int:
	return island_size


func create_blueprint() -> WorldBlueprint:
	return DioramaBlueprint.new(self)
