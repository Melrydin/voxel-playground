@tool
class_name TreeRecipes
extends RefCounted
## Tree and bush variants in the style of ref1/ref5: slender green pines with separate
## needle tufts, white birches with green tufts, round bushes. The pivot is
## the middle of the trunk foot on the ground (y = 0).

const TRUNK_HALF := 2
const SKIN := 3

var grid := VoxelGrid.new()
var ids: Dictionary[StringName, int] = {}
var rng := RandomNumberGenerator.new()
var wobble := FastNoiseLite.new()


func _init(palette: VoxelPalette, variant_seed: int) -> void:
	rng.seed = variant_seed
	wobble.seed = variant_seed
	wobble.frequency = 0.05
	for material in palette.materials:
		ids[material.name] = palette.id_of(material.name)


## Trunk, then a solid cone whose inside is hidden filler under a visible skin, then round
## clumps on its surface. The solid core keeps the filler sealed whatever the clumps do.
func build_pine(height: int) -> void:
	var crown_bottom := roundi(height * rng.randf_range(0.08, 0.14))
	var radius := height * rng.randf_range(0.12, 0.14)
	_trunk(crown_bottom + 10, &"bark")
	for y in range(crown_bottom, height):
		var reach := pine_radius(y, crown_bottom, height, radius)
		_cone_slice(y, reach, y - crown_bottom < SKIN)
	_pine_clumps(crown_bottom, height, radius)
	_tip(height)


## Separate needle tufts standing off the cone, so the dark cone shows between them (ref5);
## big at the bottom, small at the top.
func _pine_clumps(bottom: int, top: int, radius: float) -> void:
	var clumps := roundi(PI * radius * (top - bottom) / 100.0)
	for clump in clumps:
		var y := bottom + roundi(pow(rng.randf(), 1.3) * (top - bottom - 4))
		var size := lerpf(5.5, 2.5, float(y - bottom) / (top - bottom)) * rng.randf_range(0.8, 1.2)
		var angle := rng.randf() * TAU
		var out := pine_radius(y, bottom, top, radius) + size * 0.45
		var center := Vector3(cos(angle) * out, y, sin(angle) * out)
		_clump(center, size, [&"pine_green_dark", &"pine_green", &"pine_green_light"])


## Crown radius at height y: a slightly bulging cone that ends in a point.
static func pine_radius(y: int, bottom: int, top: int, radius: float) -> float:
	var along := clampf(float(y - bottom) / (top - bottom), 0.0, 1.0)
	return radius * pow(1.0 - along, 0.85)


## ref5's summer birch: a white trunk with black marks on every side and green tufts that
## hug the trunk.
func build_birch(height: int) -> void:
	_trunk(height, &"bark_birch")
	var y := rng.randi_range(3, 8)
	while y < height:
		_birch_mark(y)
		y += rng.randi_range(7, 11)
	var tufts := rng.randi_range(8, 12)
	for tuft in tufts:
		var tuft_y := lerpf(height * 0.35, height + 3.0, float(tuft) / (tufts - 1))
		var angle := tuft * 2.4 + rng.randf_range(-0.4, 0.4)
		var out := rng.randf_range(3.0, 7.0)
		var center := Vector3(cos(angle) * out, tuft_y, sin(angle) * out)
		_clump(
			center,
			rng.randf_range(4.0, 7.0),
			[&"birch_leaves_dark", &"birch_leaves", &"birch_leaves_light"]
		)


## A short black stroke across one face of the trunk.
func _birch_mark(y: int) -> void:
	var width := rng.randi_range(2, 3)
	var start := rng.randi_range(-TRUNK_HALF, TRUNK_HALF - width)
	var face := [-TRUNK_HALF, TRUNK_HALF - 1][rng.randi_range(0, 1)] as int
	var across_x := rng.randf() < 0.5
	for step in width:
		var along := start + step
		var position := Vector3i(along, y, face) if across_x else Vector3i(face, y, along)
		grid.set_voxel(position, ids[&"birch_mark"])


func build_bush(size: float) -> void:
	var blobs := rng.randi_range(2, 4)
	for blob in blobs:
		var radius := size * rng.randf_range(0.6, 1.0)
		var spread := 0.0 if blob == 0 else 0.5 * size
		var offset := Vector3(
			rng.randf_range(-spread, spread), radius * 0.6, rng.randf_range(-spread, spread)
		)
		_clump(offset, radius, [&"leaves_dark", &"undergrowth", &"undergrowth_light"])


func _trunk(height: int, material: StringName) -> void:
	grid.fill_box(
		Vector3i(-TRUNK_HALF, 0, -TRUNK_HALF),
		Vector3i(TRUNK_HALF - 1, height, TRUNK_HALF - 1),
		ids[material]
	)


## One horizontal disc of the pine cone: hidden inside, dark skin at the rim and underside.
func _cone_slice(y: int, reach: float, underside: bool) -> void:
	var limit := ceili(reach)
	for z in range(-limit, limit + 1):
		for x in range(-limit, limit + 1):
			var distance := Vector2(x + 0.5, z + 0.5).length()
			if distance > reach:
				continue
			var position := Vector3i(x, y, z)
			if grid.get_voxel(position) != 0:
				continue
			var inside := not underside and distance < reach - SKIN
			grid.set_voxel(position, ids[&"hidden"] if inside else ids[&"pine_green_dark"])


## A round lump of foliage, lit from above: `shades` = [underside, middle, top]. Only empty
## or hidden voxels are painted, so trunks and earlier clumps keep their colour.
func _clump(center: Vector3, radius: float, shades: Array) -> void:
	var low := Vector3i((center - Vector3.ONE * radius).floor())
	var high := Vector3i((center + Vector3.ONE * radius).ceil())
	for z in range(low.z, high.z + 1):
		for y in range(maxi(low.y, 0), high.y + 1):
			for x in range(low.x, high.x + 1):
				var offset := (Vector3(x, y, z) + Vector3(0.5, 0.5, 0.5) - center) / radius
				var lump := wobble.get_noise_3d(x * 3, y * 3, z * 3) * 0.25
				if offset.length_squared() > 1.0 + lump:
					continue
				var position := Vector3i(x, y, z)
				var current := grid.get_voxel(position)
				if current != 0 and current != ids[&"hidden"]:
					continue
				grid.set_voxel(position, ids[_shade(offset.y, shades)])


func _shade(height: float, shades: Array) -> StringName:
	var light := height + rng.randf_range(-0.3, 0.3)
	if light > 0.35:
		return shades[2]
	if light < -0.4:
		return shades[0]
	return shades[1]


func _tip(height: int) -> void:
	for y in range(height - 6, height + 4):
		grid.set_voxel(Vector3i(0, y, 0), ids[&"pine_green_dark"])
		grid.set_voxel(
			Vector3i(-1, y, -1), ids[&"pine_green_light"] if y > height else ids[&"pine_green_dark"]
		)
