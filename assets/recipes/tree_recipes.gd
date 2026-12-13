@tool
class_name TreeRecipes
extends RefCounted
## Tree and bush variants in the style of ref1/ref5: slender green pines with separate
## needle tufts, white birches with green tufts, branching oaks and
## bushes with shadow pockets. The pivot is
## the middle of the trunk foot on the ground (y = 0).

const TRUNK_HALF := 2
const SKIN := 3
const POCKET_THRESHOLD := 0.4
const OAK_LEAF_SHADES: Array[StringName] = [&"oak_leaves_dark", &"oak_leaves", &"oak_leaves_light"]
const ROOT_DIRECTIONS: Array[Vector3i] = [
	Vector3i.LEFT, Vector3i.FORWARD, Vector3i.RIGHT, Vector3i.BACK
]
const NEIGHBOURS: Array[Vector3i] = [
	Vector3i.UP, Vector3i.DOWN, Vector3i.LEFT, Vector3i.RIGHT, Vector3i.FORWARD, Vector3i.BACK
]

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


func _birch_mark(y: int) -> void:
	var width := rng.randi_range(2, 3)
	var start := rng.randi_range(-TRUNK_HALF, TRUNK_HALF - width)
	var face := [-TRUNK_HALF, TRUNK_HALF - 1][rng.randi_range(0, 1)] as int
	var across_x := rng.randf() < 0.5
	for step in width:
		var along := start + step
		var offset := 1 if step == width - 1 else 0
		if face > 0:
			offset = -offset
		var position := (
			Vector3i(along, y + offset, face) if across_x else Vector3i(face, y + offset, along)
		)
		grid.set_voxel(position, ids[&"birch_mark"])


## A bare oak is the same tree with every leaf removed, so the generator can swap the two in
## winter without the trunk moving.
func build_oak(height: int, bare: bool = false) -> void:
	var heading := rng.randf() * TAU
	var lean := Vector2.from_angle(heading) * height * rng.randf_range(0.16, 0.19)
	var fork := _grow_oak_stem(height, lean)
	var tips: Array[Vector3] = [Vector3(lean.x, height * 0.72, lean.y)]
	for branch in 3:
		tips.append(_grow_oak_branch(height, fork, heading + (branch + 1) * TAU / 4.0))
	for index in tips.size():
		var radius := height * (0.18 if index == 0 else rng.randf_range(0.135, 0.17))
		_grow_oak_lobe(tips[index], radius)
	var bounds := grid.bounds()
	var low := Vector3i(bounds.position)
	low.y = roundi(height * 0.25)
	_carve_pockets(low, Vector3i(bounds.end) - Vector3i.ONE, OAK_LEAF_SHADES)
	if bare:
		_strip(OAK_LEAF_SHADES)


func _strip(shades: Array[StringName]) -> void:
	var removed: Array[int] = []
	for shade in shades:
		removed.append(ids[shade])
	for key in grid.chunk_keys():
		var data := grid.get_chunk(key)
		for index in data.size():
			if data[index] in removed:
				data[index] = 0
		if data.count(0) == data.size():
			grid.erase_chunk(key)
		else:
			grid.set_chunk(key, data)


func _grow_oak_stem(height: int, lean: Vector2) -> Vector3:
	var stem_height := roundi(height * 0.68)
	var fork_height := mini(roundi(height * 0.26), 22)
	var bend := lean.orthogonal() * rng.randf_range(0.21, 0.35)
	var fork := Vector3.ZERO
	for y in range(stem_height + 1):
		var progress := float(y) / stem_height
		var offset := lean * progress + bend * sin(progress * PI)
		var center := Vector3(offset.x, y, offset.y)
		var swell := wobble.get_noise_2d(float(y) * 2.0, 0.0) * 0.7
		_paint_wood_slice(center, lerpf(3.9, 1.3, pow(progress, 0.72)) + swell)
		if y == fork_height:
			fork = center
	_add_roots(2)
	return fork


func _grow_oak_branch(height: int, fork: Vector3, heading: float) -> Vector3:
	var reach := height * rng.randf_range(0.18, 0.24)
	var offset := Vector2.from_angle(heading + rng.randf_range(-0.25, 0.25)) * reach
	var tip := Vector3(offset.x, roundf(height * rng.randf_range(0.50, 0.65)), offset.y)
	var rise := int(tip.y - fork.y)
	for step in range(1, rise + 1):
		var progress := float(step) / rise
		var center := fork.lerp(tip, progress)
		_paint_wood_slice(center, lerpf(2.5, 1.05, progress))
	return tip


func _paint_wood_slice(center: Vector3, radius: float) -> void:
	var low := Vector3i((center - Vector3.ONE * radius).floor())
	var high := Vector3i((center + Vector3.ONE * radius).ceil())
	var y := roundi(center.y)
	for z in range(low.z, high.z):
		for x in range(low.x, high.x):
			var distance := Vector2(x + 0.5 - center.x, z + 0.5 - center.z)
			if distance.length_squared() <= radius * radius:
				var position := Vector3i(x, y, z)
				grid.set_voxel(position, _bark_at(position, &"bark"))


func _grow_oak_lobe(center: Vector3, radius: float) -> void:
	var shape := Vector3(
		rng.randf_range(0.85, 1.15), rng.randf_range(0.88, 1.22), rng.randf_range(0.85, 1.15)
	)
	_clump(center, radius, OAK_LEAF_SHADES, shape)
	var outward := Vector3(center.x, 0.0, center.z).normalized()
	var shoulder := center + outward * radius * 0.64 - Vector3.UP * radius * 0.3
	_clump(shoulder, radius * 0.58, OAK_LEAF_SHADES, shape)


func build_bush(size: float) -> void:
	_crown(
		Vector3(0.0, size * 0.6, 0.0),
		size,
		[&"bush_leaves_dark", &"bush_leaves", &"bush_leaves_light"]
	)


## Overlapping balls around `center`, then dark pockets carved into their surface.
func _crown(center: Vector3, radius: float, shades: Array) -> void:
	var balls := rng.randi_range(5, 9)
	for ball in balls:
		var spread := 0.0 if ball == 0 else radius * 0.5
		var offset := Vector3(
			rng.randf_range(-spread, spread),
			rng.randf_range(-spread, spread) * 0.6,
			rng.randf_range(-spread, spread)
		)
		var size := radius * (0.75 if ball == 0 else rng.randf_range(0.45, 0.7))
		_clump(center + offset, size, shades)
	var reach := Vector3.ONE * radius * 1.4
	_carve_pockets(Vector3i((center - reach).floor()), Vector3i((center + reach).ceil()), shades)


## Removes surface leaves where the noise is high and darkens the leaves behind them, so the
## crown gets one-voxel shadow pockets (ref6/ref8).
func _carve_pockets(low: Vector3i, high: Vector3i, shades: Array) -> void:
	var leaves: Array[int] = []
	for shade: StringName in shades:
		leaves.append(ids[shade])
	var carved: Array[Vector3i] = []
	for z in range(low.z, high.z + 1):
		for y in range(maxi(low.y, 1), high.y + 1):
			for x in range(low.x, high.x + 1):
				var position := Vector3i(x, y, z)
				if _is_pocket_spot(position, leaves):
					carved.append(position)
	for position in carved:
		grid.set_voxel(position, 0)
	for position in carved:
		_darken_around(position, leaves, ids[shades[0]])


func _is_pocket_spot(position: Vector3i, leaves: Array[int]) -> bool:
	if not leaves.has(grid.get_voxel(position)):
		return false
	if wobble.get_noise_3d(position.x * 7, position.y * 7, position.z * 7) < POCKET_THRESHOLD:
		return false
	for step in NEIGHBOURS:
		if grid.get_voxel(position + step) == 0:
			return true
	return false


func _darken_around(position: Vector3i, leaves: Array[int], dark: int) -> void:
	for step in NEIGHBOURS:
		if leaves.has(grid.get_voxel(position + step)):
			grid.set_voxel(position + step, dark)


func _trunk(height: int, material: StringName) -> void:
	for y in range(height + 1):
		for z in range(-TRUNK_HALF, TRUNK_HALF):
			for x in range(-TRUNK_HALF, TRUNK_HALF):
				var position := Vector3i(x, y, z)
				grid.set_voxel(position, _bark_at(position, material))
	if material == &"bark":
		_add_roots()


func _bark_at(position: Vector3i, material: StringName) -> int:
	# Stretch the grain along the trunk and bend it sideways so the fissures taper and split.
	var bend := wobble.get_noise_2d(float(position.y) * 2.0, 27.0) * 20.0
	var grain := wobble.get_noise_3d(
		position.x * 17.0 + bend, position.y * 5.0, position.z * 17.0 - bend
	)
	if material == &"bark_birch":
		return ids[&"bark_birch_peel"] if grain > 0.22 else ids[material]
	if grain < -0.15:
		return ids[&"bark_fissure"]
	if grain > 0.16:
		return ids[&"bark_ridge"]
	return ids[material]


func _add_roots(extra_length: int = 0) -> void:
	for index in ROOT_DIRECTIONS.size():
		var direction := ROOT_DIRECTIONS[index]
		var offset := Vector3i(direction.z, 0, direction.x) * posmod(wobble.seed + index, 2)
		var length := TRUNK_HALF + 1 + posmod(wobble.seed + index, 3) + extra_length
		for distance in range(1, length + 1):
			for y in range(length - distance + 1):
				var position := offset + direction * distance + Vector3i.UP * y
				if grid.get_voxel(position) == 0:
					grid.set_voxel(position, _bark_at(position, &"bark"))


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
func _clump(center: Vector3, radius: float, shades: Array, shape: Vector3 = Vector3.ONE) -> void:
	var reach := radius * shape
	var low := Vector3i((center - reach).floor())
	var high := Vector3i((center + reach).ceil())
	for z in range(low.z, high.z + 1):
		for y in range(maxi(low.y, 0), high.y + 1):
			for x in range(low.x, high.x + 1):
				var offset := (Vector3(x, y, z) + Vector3(0.5, 0.5, 0.5) - center) / radius / shape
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
