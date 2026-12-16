class_name VegetationView
extends RefCounted
## Hands the `--vegetation` experiment to the generator before it builds the asset tiles.


static func configure(generator: WorldGenerator, flags: ExperimentFlags) -> void:
	generator.vegetation_shadows = flags.vegetation == ExperimentFlags.VEGETATION_SHADOWS
	generator.vegetation_forest = flags.vegetation == ExperimentFlags.VEGETATION_FOREST
	if flags.terrain_shadow >= 0.0 and generator.params != null:
		var params := generator.params.duplicate() as WorldParams
		params.terrain_shadow_distance = flags.terrain_shadow
		generator.params = params
