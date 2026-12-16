@tool
class_name SeasonalAssets
extends RefCounted
## Leafless twins of the placed trees. They are meshed with the placed assets but never placed
## themselves: in winter every tile of a tree swaps its MultiMesh mesh for its twin's, so a
## season change rebuilds nothing.

const VARIANTS: Dictionary[StringName, StringName] = {
	&"oak_1": &"oak_1_bare",
	&"oak_2": &"oak_2_bare",
	&"oak_3": &"oak_3_bare",
}
## Each tile instance remembers its asset under this meta key.
const ASSET_META := &"asset"

var leafless := false
var _full: Dictionary[StringName, ArrayMesh] = {}
var _half: Dictionary[StringName, ArrayMesh] = {}


## The placed assets plus the twins of those that have one.
static func with_variants(
	placed: Dictionary[StringName, VoxelAsset], available: Dictionary[StringName, VoxelAsset]
) -> Dictionary[StringName, VoxelAsset]:
	var result := placed.duplicate()
	for asset_name in placed:
		var variant: StringName = VARIANTS.get(asset_name, &"")
		if available.has(variant):
			result[variant] = available[variant]
	return result


## Full meshes for the near layer, half-resolution copies for the shadow and far layers.
func remember(
	full: Dictionary[StringName, ArrayMesh], half: Dictionary[StringName, ArrayMesh]
) -> void:
	_full = full
	_half = half


func apply(near: Node3D, shadows: Node3D, far: Node3D) -> void:
	_swap_layer(near, _full)
	_swap_layer(shadows, _half)
	_swap_layer(far, _half)


func apply_proxy(proxy: MeshInstance3D) -> void:
	var variant := ForestProxy.LEAFLESS_META if leafless else ForestProxy.LEAFED_META
	proxy.mesh = proxy.get_meta(variant)


func _swap_layer(layer: Node3D, meshes: Dictionary[StringName, ArrayMesh]) -> void:
	for child in layer.get_children():
		var asset_name: StringName = child.get_meta(ASSET_META, &"")
		if not VARIANTS.has(asset_name):
			continue
		var shown := VARIANTS[asset_name] if leafless else asset_name
		if meshes.has(shown):
			(child as MultiMeshInstance3D).multimesh.mesh = meshes[shown]
