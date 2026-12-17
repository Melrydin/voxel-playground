class_name BakedVillager
extends Resource
## One villager body baked for villager.gdshader: the mesh in bind pose with each vertex's
## bone in UV.x, and every animation frame's bone matrices in a float texture.

## The body types, shared by the baking tool, the director and its tests.
const BODIES: Array[StringName] = [&"villager_man", &"villager_woman"]
const FOLDER := "res://assets/characters/baked"

## Bind-pose surface without skin; UV.x is the bone (skin bind) index, the weight is 1.
@export var mesh: Mesh
@export var crowd_mesh: Mesh
## FORMAT_RGBAF. Three texels per bone hold the rows of its 3 × 4 skinning matrix; one row of
## texels per frame, the clips one after another.
@export var bones: ImageTexture
## Clip name to Vector3i(first row, frame count, loops ? 1 : 0).
@export var clips: Dictionary = {}
@export var fps: int = 30


static func path_of(body: StringName) -> String:
	return FOLDER.path_join(String(body) + ".res")
