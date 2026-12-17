class_name Herd
extends RefCounted
## All agents of one species as parallel packed arrays: index i is one agent in every array.

## What an agent does besides walking; the renderer maps it to a clip.
enum Action { NONE = 0, WORK = 1, WAVE = 2 }

var species: StringName
## Metres on the ground plane (x, z).
var positions := PackedVector2Array()
## Radians about the vertical axis; 0 faces +z.
var headings := PackedFloat32Array()
## Metres per second of the current step.
var speeds := PackedFloat32Array()
## Gait cycles walked so far; the shader swings the legs by its fraction.
var phases := PackedFloat32Array()
var goals := PackedVector2Array()
var tiers := PackedByteArray()
## Seconds the agent still stands, grazing or looking around, before it walks on.
var waits := PackedFloat32Array()
## Seconds not yet simulated: mid and far agents collect them until they are stepped.
var pending := PackedFloat32Array()
## What an agent does besides walking; villagers work at a stop (Action.WORK).
var actions := PackedByteArray()
## Where the herd may roam, in metres; an empty rect means the whole map.
var home := Rect2()
var walk_speed := 0.5


func _init(species_name: StringName) -> void:
	species = species_name


func add(position: Vector2, heading: float) -> int:
	positions.append(position)
	headings.append(heading)
	speeds.append(0.0)
	phases.append(0.0)
	goals.append(position)
	tiers.append(0)
	waits.append(0.0)
	pending.append(0.0)
	actions.append(0)
	return positions.size() - 1


func size() -> int:
	return positions.size()
