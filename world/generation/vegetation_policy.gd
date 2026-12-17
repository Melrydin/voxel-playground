@tool
class_name VegetationPolicy
extends RefCounted
## Asset groups and their shadow range under `--vegetation=shadows`. Unknown assets keep the
## regular shadow range.

const LARGE_TREE := &"large_tree"
const BUSH := &"bush"
const BUILDING := &"building"
const OTHER := &"other"
const BUSH_SHADOW_METRES := 30.0
const LARGE_TREE_SHADOW_METRES := 60.0
const GROUPS: Dictionary[StringName, StringName] = {
	&"oak_1": LARGE_TREE,
	&"oak_2": LARGE_TREE,
	&"oak_3": LARGE_TREE,
	&"oak_1_bare": LARGE_TREE,
	&"oak_2_bare": LARGE_TREE,
	&"oak_3_bare": LARGE_TREE,
	&"pine_1": LARGE_TREE,
	&"pine_2": LARGE_TREE,
	&"pine_3": LARGE_TREE,
	&"pine_4": LARGE_TREE,
	&"pine_5": LARGE_TREE,
	&"pine_6": LARGE_TREE,
	&"birch_1": LARGE_TREE,
	&"birch_2": LARGE_TREE,
	&"bush_1": BUSH,
	&"bush_2": BUSH,
	&"bush_3": BUSH,
	&"cabin": BUILDING,
	&"factory_hall": BUILDING,
	&"workshop": BUILDING,
	&"sheep_pen": BUILDING,
}


static func group_of(asset_name: StringName) -> StringName:
	return GROUPS.get(asset_name, OTHER)


## Metres within which the group's instances cast their shadow; other groups keep `fallback`.
static func shadow_distance(group: StringName, fallback: float) -> float:
	if group == BUSH:
		return BUSH_SHADOW_METRES
	if group == LARGE_TREE:
		return LARGE_TREE_SHADOW_METRES
	return fallback
