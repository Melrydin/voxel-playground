@tool
class_name SheepRecipe
extends RefCounted
## A fluffy white sheep with a dark face and legs, facing +z. The pivot is the middle of its
## feet on the ground (y = 0). Only the legs reach below LEG_TOP, so creature.gdshader can
## swing everything down there without tearing the wool.

const LEG_TOP := 8
const LEG_X: Array[int] = [-5, 3]
const LEG_Z: Array[int] = [-6, 3]
const HOOF_TOP := 1
const BODY_CENTER := Vector3(-0.5, 14.5, -1.0)
const BODY_RADII := Vector3(6.4, 6.4, 8.0)
const HEAD_CENTER := Vector3(-0.5, 16.0, 7.8)
const HEAD_RADII := Vector3(2.6, 3.0, 2.6)
const FLUFF_BALLS := 7

var grid := VoxelGrid.new()
var _wool: int
var _face: int
var _hoof: int
var _rng := RandomNumberGenerator.new()


func _init(palette: VoxelPalette, variant_seed: int) -> void:
	_rng.seed = variant_seed
	_wool = palette.id_of(&"wool")
	_face = palette.id_of(&"wool_dark")
	_hoof = palette.id_of(&"hoof")


func build() -> VoxelGrid:
	_build_legs()
	_ball(BODY_CENTER, BODY_RADII, _wool)
	_build_fluff()
	_ball(HEAD_CENTER, HEAD_RADII, _face)
	_ball(HEAD_CENTER + Vector3(0.0, 2.6, -0.8), Vector3(2.4, 1.4, 2.0), _wool)
	for ear_x in [-4, 3]:
		grid.fill_box(Vector3i(ear_x, 17, 6), Vector3i(ear_x, 17, 7), _face)
	_ball(BODY_CENTER + Vector3(0.0, 1.0, -BODY_RADII.z - 0.5), Vector3.ONE * 1.2, _wool)
	return grid


func _build_legs() -> void:
	for leg_x in LEG_X:
		for leg_z in LEG_Z:
			grid.fill_box(
				Vector3i(leg_x, 0, leg_z), Vector3i(leg_x + 1, HOOF_TOP, leg_z + 1), _hoof
			)
			grid.fill_box(
				Vector3i(leg_x, HOOF_TOP + 1, leg_z),
				Vector3i(leg_x + 1, LEG_TOP - 1, leg_z + 1),
				_face
			)


## Small wool balls over the back and flanks, so the outline is lumpy like a fleece.
func _build_fluff() -> void:
	for ball in FLUFF_BALLS:
		var offset := Vector3(
			_rng.randf_range(-BODY_RADII.x, BODY_RADII.x) * 0.8,
			_rng.randf_range(0.2, 1.0) * BODY_RADII.y,
			_rng.randf_range(-BODY_RADII.z, BODY_RADII.z) * 0.8
		)
		_ball(BODY_CENTER + offset * 0.75, Vector3.ONE * _rng.randf_range(1.8, 2.8), _wool)


## An ellipsoid that never reaches below LEG_TOP.
func _ball(center: Vector3, radii: Vector3, id: int) -> void:
	var low := Vector3i((center - radii).floor())
	var high := Vector3i((center + radii).ceil())
	for y in range(maxi(low.y, LEG_TOP), high.y + 1):
		for z in range(low.z, high.z + 1):
			for x in range(low.x, high.x + 1):
				var local := (Vector3(x, y, z) + Vector3.ONE * 0.5 - center) / radii
				if local.length_squared() <= 1.0:
					grid.set_voxel(Vector3i(x, y, z), id)
