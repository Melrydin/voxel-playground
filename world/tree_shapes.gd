@tool
class_name TreeShapes
extends RefCounted
## Voxel shapes for trees. Crowns are closed shells, not solid volumes: the inside is never
## seen, and filling it would multiply the build time.

const CROWN_HOLE_CHANCE := 0.08

var grid: VoxelGrid
var ids: Dictionary[StringName, int] = {}
var rng := RandomNumberGenerator.new()
## Lumps on crowns and pine tiers, so they read as foliage clumps instead of smooth domes.
var bumps := FastNoiseLite.new()


func _init(target: VoxelGrid, palette: VoxelPalette, noise_seed: int) -> void:
	grid = target
	rng.seed = noise_seed * 31337 + 5
	bumps.seed = noise_seed + 101
	bumps.frequency = 0.12
	for material in palette.materials:
		ids[material.name] = palette.id_of(material.name)


func build_deciduous(base: Vector3i, scale: float) -> void:
	var height := roundi(rng.randf_range(70.0, 110.0) * scale)
	_trunk(base, 4, height, &"bark")
	var top := Vector3(base) + Vector3(0.5, height, 0.5)
	for side in [-1, 1]:
		var tip := (
			top
			+ (
				Vector3(
					side * rng.randf_range(16.0, 26.0), -height * 0.25, rng.randf_range(-12.0, 12.0)
				)
				* scale
			)
		)
		_branch(Vector3(base) + Vector3(0.5, height * 0.55, 0.5), tip)
	for blob in rng.randi_range(4, 6):
		var offset := (
			Vector3(rng.randf_range(-30, 30), rng.randf_range(-6, 18), rng.randf_range(-30, 30))
			* scale
		)
		var radius := rng.randf_range(30.0, 45.0) * scale
		_crown_ellipsoid(
			top + offset,
			Vector3(radius, radius * 0.75, radius),
			[&"leaves_dark", &"leaves", &"leaves_light"]
		)


func build_pine(base: Vector3i, scale: float) -> void:
	var height := roundi(rng.randf_range(180.0, 260.0) * scale)
	_trunk(base, 3, roundi(height * 0.9), &"bark")
	var tiers := rng.randi_range(6, 9)
	var first := roundi(15 * scale)
	var step := float(height - first) / tiers
	for tier in tiers:
		var bottom := base.y + first + roundi(tier * step)
		var radius := 40.0 * scale * (1.0 - float(tier) / (tiers + 1))
		var tier_height := roundi(step * 1.7)
		_cone(Vector3(base) + Vector3(0.5, 0, 0.5), bottom, bottom + tier_height, radius)


func build_bush(base: Vector3i, scale: float) -> void:
	for blob in rng.randi_range(1, 3):
		var offset := Vector3(rng.randf_range(-10, 10), 0, rng.randf_range(-10, 10)) * scale
		var radius := rng.randf_range(10.0, 20.0) * scale
		var center := Vector3(base) + offset + Vector3(0, radius * 0.4, 0)
		_crown_ellipsoid(
			center, Vector3(radius, radius * 0.7, radius), [&"leaves_dark", &"leaves", &"leaves"]
		)


func _trunk(base: Vector3i, half_width: int, height: int, material: StringName) -> void:
	var low := base - Vector3i(half_width, 0, half_width)
	grid.fill_box(
		low, low + Vector3i(half_width * 2 - 1, height, half_width * 2 - 1), ids[material]
	)


func _branch(from: Vector3, to: Vector3) -> void:
	var steps := ceili(from.distance_to(to))
	for i in steps + 1:
		var point := from.lerp(to, float(i) / steps)
		grid.fill_box(
			Vector3i(point.floor()), Vector3i(point.floor()) + Vector3i(1, 1, 1), ids[&"bark"]
		)


## Upper and lower shell of an ellipsoid, each column filled down far enough to meet its
## neighbours so the silhouette has no gaps. `shades` = [bottom, middle, top] materials.
func _crown_ellipsoid(center: Vector3, radii: Vector3, shades: Array) -> void:
	for x in range(floori(center.x - radii.x), ceili(center.x + radii.x) + 1):
		for z in range(floori(center.z - radii.z), ceili(center.z + radii.z) + 1):
			var half := _half_height(center, radii, x, z)
			if half < 0.0:
				continue
			var reach := _neighbour_min_half(center, radii, x, z)
			var top := floori(center.y + half)
			var top_from := mini(floori(center.y + reach) - 1, top - 1)
			_fill_crown_column(Vector2i(x, z), top_from, top, center.y, radii.y, shades, true)
			var bottom := ceili(center.y - half)
			var bottom_to := maxi(ceili(center.y - reach) + 1, bottom + 1)
			_fill_crown_column(Vector2i(x, z), bottom, bottom_to, center.y, radii.y, shades, false)
			_seal_gap(Vector2i(x, z), bottom_to + 1, top_from - 1)


func _half_height(center: Vector3, radii: Vector3, x: int, z: int) -> float:
	var dx := (x + 0.5 - center.x) / radii.x
	var dz := (z + 0.5 - center.z) / radii.z
	var rest := 1.0 - dx * dx - dz * dz
	if rest < 0.0:
		return -1.0
	# The lump fades out towards the rim, so neighbouring columns still close the silhouette.
	var lump := bumps.get_noise_2d(x, z) * radii.y * 0.22 * sqrt(rest)
	return radii.y * sqrt(rest) + lump


func _neighbour_min_half(center: Vector3, radii: Vector3, x: int, z: int) -> float:
	var lowest := INF
	for offset in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
		lowest = minf(lowest, maxf(_half_height(center, radii, x + offset.x, z + offset.y), 0.0))
	return lowest


## Holes only ever open the outermost voxel of an upper shell, so the shell behind them
## stays closed and the sealed hollow never shows.
func _fill_crown_column(
	column: Vector2i,
	from: int,
	to: int,
	center_y: float,
	radius_y: float,
	shades: Array,
	upper: bool
) -> void:
	for y in range(from, to + 1):
		if upper and y == to and from < to and rng.randf() < CROWN_HOLE_CHANCE:
			continue
		var position := Vector3i(column.x, y, column.y)
		var current := grid.get_voxel(position)
		if current == ids[&"bark"]:
			continue
		var relative := (y - center_y) / radius_y + rng.randf_range(-0.25, 0.25)
		var shade: StringName = (
			shades[0] if relative < -0.35 else (shades[2] if relative > 0.45 else shades[1])
		)
		grid.set_voxel(position, ids[shade])


## Fills the two ends of a column's hollow with the hidden filler, so the shell faces
## around it are culled. Occupied voxels are left alone.
func _seal_gap(column: Vector2i, low: int, high: int) -> void:
	if high < low:
		return
	for y in [low, high]:
		var position := Vector3i(column.x, y, column.y)
		if grid.get_voxel(position) == 0:
			grid.set_voxel(position, ids[&"hidden"])


## A visible underside at the tier bottom, then the hollow above it sealed at both ends.
## Too short a gap to seal is filled solid, or the neighbours' filler shows through it.
func _close_cone_column(column: Vector2i, bottom: int, low: int) -> void:
	if low <= bottom:
		return
	if low <= bottom + 2:
		for y in range(bottom, low):
			grid.set_voxel(Vector3i(column.x, y, column.y), ids[&"pine_dark"])
		return
	var floor_position := Vector3i(column.x, bottom, column.y)
	if grid.get_voxel(floor_position) == 0:
		grid.set_voxel(floor_position, ids[&"pine_dark"])
	_seal_gap(column, bottom + 1, low - 1)


## Cone shell for one pine tier; the rim is filled down to the tier bottom.
func _cone(axis: Vector3, bottom: int, top: int, radius: float) -> void:
	var height := float(top - bottom)
	for x in range(floori(axis.x - radius), ceili(axis.x + radius) + 1):
		for z in range(floori(axis.z - radius), ceili(axis.z + radius) + 1):
			var distance := Vector2(x + 0.5 - axis.x, z + 0.5 - axis.z).length()
			if distance > radius:
				continue
			var lump := roundi(bumps.get_noise_2d(x * 2, z * 2) * 3.0)
			var surface := bottom + floori(height * (1.0 - distance / radius)) + lump
			var depth := ceili(height / radius) + 6
			var low := bottom if distance > radius - 3.0 else maxi(bottom, surface - depth)
			_close_cone_column(Vector2i(x, z), bottom, low)
			for y in range(low, surface + 1):
				var shade := (
					&"pine_dark" if rng.randf() < 0.3 + 0.3 * float(y - bottom < 3) else &"pine"
				)
				grid.set_voxel(Vector3i(x, y, z), ids[shade])
