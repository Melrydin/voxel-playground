@tool
class_name VegetationLayers
extends RefCounted
## The `--vegetation=shadows` layout of one asset tile, applied after AssetTiles has made its Near,
## Shadows and Far instances. Groups with their own shadow distance get their shadow from the
## half-resolution Shadows copy alone, between 0 and that distance and whatever the visual
## lod_distance is; their Far copy casts nothing. Other groups keep the Far copy's shadow.

## Godot measures a visibility range to the centre of an instance's bounds and keeps both ends
## inclusive, so Far starts a hair past the metre where Near ends.
const HANDOVER_GAP := 0.00002
const MAX_WIND_STRENGTH := 2.0
const WIND_REFERENCE_HEIGHT := 5.0


static func apply(
	tiles: AssetTiles,
	near: MultiMeshInstance3D,
	shadow: MultiMeshInstance3D,
	far: MultiMeshInstance3D,
	placed: Array
) -> void:
	var asset_name: StringName = near.get_meta(SeasonalAssets.ASSET_META)
	var group := VegetationPolicy.group_of(asset_name)
	var reach := VegetationPolicy.shadow_distance(group, -1.0)
	if reach >= 0.0:
		shadow.visibility_range_end = reach
		far.cast_shadow = AssetTiles.NO_SHADOW
	far.visibility_range_begin = tiles.lod_distance + HANDOVER_GAP
	var bounds := tile_bounds(tiles, asset_name, placed)
	for instance in [near, shadow, far]:
		instance.custom_aabb = bounds


## One bounds for every layer of the tile: they share their distance reference, and it covers
## every mesh the tile can show (full, half, leafless twin) swayed by the strongest wind.
static func tile_bounds(tiles: AssetTiles, asset_name: StringName, placed: Array) -> AABB:
	var meshes: Array[ArrayMesh] = []
	for name in [asset_name, SeasonalAssets.VARIANTS.get(asset_name, &"")]:
		for source in [tiles.full, tiles.half]:
			if source.has(name):
				meshes.append(source[name])
	var bounds := AABB()
	var first := true
	for transform: Transform3D in placed:
		for mesh in meshes:
			var box := transform * mesh.get_aabb()
			bounds = box if first else bounds.merge(box)
			first = false
	var group := VegetationPolicy.group_of(asset_name)
	return bounds.grow(0.0 if group == VegetationPolicy.BUILDING else sway_reach(tiles, meshes))


## Metres a crown can leave its mesh bounds: the shader moves a vertex by sway · (height / 5 m)².
static func sway_reach(tiles: AssetTiles, meshes: Array[ArrayMesh]) -> float:
	var reach := 0.0
	for mesh in meshes:
		var ratio := mesh.get_aabb().end.y / WIND_REFERENCE_HEIGHT
		reach = maxf(reach, MAX_WIND_STRENGTH * tiles.wind_sway * ratio * ratio)
	return reach
