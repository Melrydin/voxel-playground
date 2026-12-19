@tool
class_name PlaygroundParams
extends WorldParams

const ASSET_FOLDER := "res://assets/voxel"
const LOD_FOLDER := ASSET_FOLDER + "/" + AssetLibrary.LOD_SUBFOLDER
const OAKS: Array[StringName] = [&"oak_1", &"oak_2", &"oak_3"]
const BUSHES: Array[StringName] = [&"bush_1", &"bush_2", &"bush_3"]
const VARIANTS: Dictionary[StringName, StringName] = {
	&"oak_1": &"oak_1_bare",
	&"oak_2": &"oak_2_bare",
	&"oak_3": &"oak_3_bare",
}

@export_range(0.0, 1.0) var grass_tuft_density: float = 0.04
@export_range(0.0, 1.0) var flower_density: float = 0.004


func _init() -> void:
	still_assets = [&"cabin", &"factory_hall", &"workshop", &"sheep_pen"]
	full_shadow_assets = [&"cabin"]
	leafless_variants = VARIANTS.duplicate()


func build_default_palette() -> VoxelPalette:
	return DefaultPalette.build()
