@tool
class_name VoxelMaterialDef
extends Resource
## One voxel material: a flat colour with per-voxel brightness jitter, optionally glowing.

@export var name: StringName
## sRGB base colour.
@export var color: Color = Color.WHITE
## Empty, or four sRGB colours: spring, summer, autumn, winter. Empty means summer all year.
@export var season_colors: PackedColorArray = PackedColorArray()
## Maximum relative brightness deviation per voxel (0..1).
@export_range(0.0, 1.0) var variation: float = 0.08
@export var emissive: bool = false
@export var emission_energy: float = 0.0
## Solid for culling and AO, but never drawn: seals the inside of hollow shells.
@export var hidden: bool = false
## Drawn into its own surface by the water shader; still solid for culling, the water is opaque.
@export var liquid: bool = false
