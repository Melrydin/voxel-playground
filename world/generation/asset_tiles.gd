@tool
class_name AssetTiles
extends RefCounted
## Turns placements into MultiMesh tiles: one per asset and tile, holding every placement of
## that asset in the tile. Near the camera the full mesh shows and the half-resolution copy
## casts the shadow; beyond lod_distance the copy replaces both. Shared by the generator,
## which fills three global layers, and the streamer, which fills three layers per region.

const SHADOWS_ONLY := GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
const NO_SHADOW := GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
const SHADOW_ON := GeometryInstance3D.SHADOW_CASTING_SETTING_ON
const MAX_WIND_STRENGTH := 2.0

var full: Dictionary[StringName, ArrayMesh] = {}
var half: Dictionary[StringName, ArrayMesh] = {}
var voxel_size := 0.05
var lod_distance := 70.0
var tile_size := 240
## Experiments `--vegetation=tiles` and `--vegetation=shadows`; both off keeps the reference layout.
var group_tiles := false
var group_shadows := false
## Metres a 5 m crown sways at most with `wind_strength` 1; the grouped tiles pad their bounds by it.
var wind_sway := 0.0


## Fills the three layers; assets without a full mesh are skipped. Returns the triangles drawn
## by all full instances together.
func spawn(
	near_layer: Node3D, shadow_layer: Node3D, far_layer: Node3D, placements: Array[AssetPlacement]
) -> int:
	var tiles := transforms_by_tile(placements)
	var triangles := 0
	for asset_name in tiles:
		if not full.has(asset_name):
			continue
		for tile: Vector2i in tiles[asset_name]:
			var placed: Array = tiles[asset_name][tile]
			var near := multimesh_instance(
				full[asset_name], placed, "%s_%d_%d" % [asset_name, tile.x, tile.y]
			)
			near.set_meta(&"tile", tile)
			_pad_for_wind(near, asset_name)
			near.set_meta(SeasonalAssets.ASSET_META, asset_name)
			near_layer.add_child(near)
			_add_lod(near, half.get(asset_name), placed, shadow_layer, far_layer)
			triangles += (
				GenerationStats.count_triangles({Vector3i.ZERO: full[asset_name]}) * placed.size()
			)
	return triangles


## Asset name → tile → transforms. Turning about the pivot in 90° steps keeps every voxel on
## the world's voxel grid.
func transforms_by_tile(placements: Array[AssetPlacement]) -> Dictionary[StringName, Dictionary]:
	var tiles: Dictionary[StringName, Dictionary] = {}
	for placement in placements:
		var tile := (
			Vector2i(placement.position.x, placement.position.z) / _width_of(placement.asset)
		)
		var by_tile: Dictionary = tiles.get_or_add(placement.asset, {})
		var basis := Basis(Vector3.UP, placement.quarter_turns * PI / 2.0)
		var origin := Vector3(placement.position) * voxel_size
		by_tile.get_or_add(tile, []).append(Transform3D(basis, origin))
	return tiles


func _width_of(asset_name: StringName) -> int:
	if not group_tiles:
		return tile_size
	return VegetationPolicy.tile_width(VegetationPolicy.group_of(asset_name), tile_size)


## Metres within which the shadow copy casts. Shorter than lod_distance, the far copy casts no
## shadow, so that every distance has one caster or, past the range, none.
func _shadow_reach(asset_name: StringName) -> float:
	if not group_shadows:
		return lod_distance
	var group := VegetationPolicy.group_of(asset_name)
	return minf(VegetationPolicy.shadow_distance(group, lod_distance), lod_distance)


## The vertex shader sways crowns beyond the mesh's bounds, so a narrow tile could be culled while a
## swayed crown still reaches into the view. Only the grouped tiles pad, the reference stays as it is.
func _pad_for_wind(instance: MultiMeshInstance3D, asset_name: StringName) -> void:
	if not (group_tiles or group_shadows) or wind_sway <= 0.0:
		return
	if VegetationPolicy.group_of(asset_name) == VegetationPolicy.BUILDING:
		return
	var height := instance.multimesh.mesh.get_aabb().end.y / 5.0
	instance.extra_cull_margin = MAX_WIND_STRENGTH * wind_sway * height * height


## Without a copy the full mesh shows at every distance and casts its own shadow.
func _add_lod(
	near: MultiMeshInstance3D,
	lod_mesh: ArrayMesh,
	placed: Array,
	shadow_layer: Node3D,
	far_layer: Node3D
) -> void:
	if lod_mesh == null:
		near.cast_shadow = SHADOW_ON
		return
	var shadow := multimesh_instance(lod_mesh, placed, near.name)
	var far := multimesh_instance(lod_mesh, placed, near.name)
	shadow.set_meta(SeasonalAssets.ASSET_META, near.get_meta(SeasonalAssets.ASSET_META))
	far.set_meta(SeasonalAssets.ASSET_META, near.get_meta(SeasonalAssets.ASSET_META))
	_pad_for_wind(shadow, near.get_meta(SeasonalAssets.ASSET_META))
	_pad_for_wind(far, near.get_meta(SeasonalAssets.ASSET_META))
	near.cast_shadow = NO_SHADOW
	shadow.cast_shadow = SHADOWS_ONLY
	var reach := _shadow_reach(near.get_meta(SeasonalAssets.ASSET_META))
	far.cast_shadow = SHADOW_ON if reach >= lod_distance else NO_SHADOW
	near.visibility_range_end = lod_distance
	shadow.visibility_range_end = reach
	far.visibility_range_begin = lod_distance
	shadow_layer.add_child(shadow)
	far_layer.add_child(far)


static func multimesh_instance(
	mesh: ArrayMesh, placed: Array, instance_name: String
) -> MultiMeshInstance3D:
	var multimesh := MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.mesh = mesh
	multimesh.instance_count = placed.size()
	for index in placed.size():
		multimesh.set_instance_transform(index, placed[index])
	var instance := MultiMeshInstance3D.new()
	instance.name = instance_name
	instance.multimesh = multimesh
	return instance
