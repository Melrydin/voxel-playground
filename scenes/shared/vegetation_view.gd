class_name VegetationView
extends RefCounted
## Hands the `--vegetation` experiment to the generator before it builds the asset tiles.


static func configure(generator: WorldGenerator, flags: ExperimentFlags) -> void:
	generator.vegetation_shadows = flags.vegetation == ExperimentFlags.VEGETATION_SHADOWS
	generator.vegetation_forest = flags.vegetation == ExperimentFlags.VEGETATION_FOREST
