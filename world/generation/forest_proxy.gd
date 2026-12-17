@tool
class_name ForestProxy
extends RefCounted

const GROUP_WIDTH := 512
const START_DISTANCE := 100.0
const TRANSFORMS_META := &"tree_transforms"
const LEAFLESS_META := &"leafless_proxy"
const LEAFED_META := &"leafed_proxy"
const SHADER_PATCHES := {
	"instance_origin = MODEL_MATRIX[3].xyz;":
	"instance_origin = (MODEL_MATRIX * vec4(CUSTOM0.xyz, 1.0)).xyz;",
	"max(VERTEX.y, 0.0)": "max(VERTEX.y - CUSTOM0.y, 0.0)",
}


## Snapshot of one tree tile. The worker only reads copied transforms and value types.
class TreeTile:
	extends RefCounted
	var asset: StringName
	var crown_bounds: AABB
	var wood_bounds: AABB
	var leafless_variant: bool
	var transforms: Array[Transform3D] = []


static func group_key(cell: Vector2i, width: int) -> Vector2i:
	return Vector2i(floori(float(cell.x) / width), floori(float(cell.y) / width))


static func accepts(tree: bool, building: bool) -> bool:
	return tree and not building


static func make_material(tiles: AssetTiles) -> ShaderMaterial:
	var shader := Shader.new()
	shader.code = patch_shader(WorldMaterials.SHADER.code)
	var material := ShaderMaterial.new()
	material.shader = shader
	material.set_shader_parameter(&"voxel_size", tiles.voxel_size * 2.0)
	material.set_shader_parameter(&"wind_sway", tiles.wind_sway)
	return material


## The proxy has many tree pivots in one mesh, so each vertex carries its own. A replace that finds
## no anchor would leave the wind on the identity model origin, so it is logged.
static func patch_shader(source: String) -> String:
	var patched := source
	for anchor in SHADER_PATCHES:
		if not patched.contains(anchor):
			Log.error("forest proxy shader anchor missing: %s" % anchor, "ForestProxy")
			continue
		patched = patched.replace(anchor, SHADER_PATCHES[anchor])
	return patched


static func build_arrays(tiles: Array[TreeTile]) -> Array[Array]:
	var palette := DefaultPalette.build()
	var summer := _begin_surface()
	var winter := _begin_surface()
	for tile in tiles:
		for tree: Transform3D in tile.transforms:
			_add_crown(summer, tree, tile.crown_bounds, tile.asset, palette)
			if not tile.leafless_variant:
				_add_crown(winter, tree, tile.crown_bounds, tile.asset, palette)
			_add_wood(summer, tree, tile.wood_bounds, tile.asset, palette, false)
			_add_wood(winter, tree, tile.wood_bounds, tile.asset, palette, tile.leafless_variant)
	summer.index()
	winter.index()
	return [summer.commit_to_arrays(), winter.commit_to_arrays()]


static func make_instance(surfaces: Array[Array], material: ShaderMaterial) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.mesh = _make_mesh(surfaces[0], material)
	instance.set_meta(LEAFED_META, instance.mesh)
	instance.set_meta(LEAFLESS_META, _make_mesh(surfaces[1], material))
	return instance


static func _begin_surface() -> SurfaceTool:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	surface.set_custom_format(0, SurfaceTool.CUSTOM_RGB_FLOAT)
	return surface


static func _make_mesh(arrays: Array, material: ShaderMaterial) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	var format := Mesh.ARRAY_CUSTOM_RGB_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, format)
	mesh.surface_set_material(0, material)
	return mesh


static func _add_crown(
	surface: SurfaceTool, tree: Transform3D, bounds: AABB, asset: StringName, palette: VoxelPalette
) -> void:
	var pine := String(asset).begins_with("pine")
	var birch := String(asset).begins_with("birch")
	var foliage := &"pine_green" if pine else (&"birch_leaves" if birch else &"oak_leaves")
	var leaves := palette.id_of(foliage)
	var height := bounds.end.y
	var width := minf(bounds.size.x, bounds.size.z)
	var centre := bounds.get_center()
	centre.y = 0.0
	if pine or birch:
		_add_lobe(surface, tree, centre, Vector3(height * 0.28, height, width * 0.42), leaves)
		return
	_add_lobe(surface, tree, centre, Vector3(height * 0.55, height, width * 0.29), leaves)
	for direction: Vector3 in [Vector3.RIGHT, Vector3.FORWARD, Vector3.LEFT]:
		var offset := direction * width * 0.24
		_add_lobe(
			surface,
			tree,
			centre + offset,
			Vector3(height * 0.40, height * 0.87, width * 0.22),
			leaves
		)


static func _add_lobe(
	surface: SurfaceTool, tree: Transform3D, centre: Vector3, profile: Vector3, color: int
) -> void:
	var shoulder := lerpf(profile.x, profile.y, 0.25)
	var cap := lerpf(profile.x, profile.y, 0.78)
	_add_step(surface, tree, centre, Vector3(profile.x, shoulder, profile.z * 0.75), color)
	_add_step(surface, tree, centre, Vector3(shoulder, cap, profile.z), color)
	_add_step(surface, tree, centre, Vector3(cap, profile.y, profile.z * 0.70), color)


static func _add_wood(
	surface: SurfaceTool,
	tree: Transform3D,
	bounds: AABB,
	asset: StringName,
	palette: VoxelPalette,
	branched: bool
) -> void:
	var height := bounds.end.y
	var width := minf(bounds.size.x, bounds.size.z)
	var bark := palette.id_of(&"bark_birch" if String(asset).begins_with("birch") else &"bark")
	var radius := clampf(width * 0.052, 0.07, 0.19)
	var lean := bounds.get_center() * Vector3(1.0, 0.0, 1.0)
	var fork := lean * 0.6 + Vector3.UP * (height * 0.55)
	_add_branch(surface, tree, Vector3.ZERO, fork, radius, bark)
	if not branched:
		return
	_add_branch(surface, tree, fork, lean + Vector3.UP * height, radius * 0.74, bark)
	for direction: Vector3 in [Vector3.RIGHT, Vector3.FORWARD, Vector3.LEFT]:
		var tip := lean + direction * (width * 0.32) + Vector3.UP * (height * 0.90)
		_add_branch(surface, tree, fork, tip, radius * 0.57, bark)


static func _add_branch(
	surface: SurfaceTool, tree: Transform3D, start: Vector3, end: Vector3, width: float, color: int
) -> void:
	var axis := end - start
	var branch := tree * Transform3D(Basis(Quaternion(Vector3.UP, axis.normalized())), start)
	_add_box(surface, branch, Vector3(width, axis.length(), width), color, tree.origin)


## Clip each tier's corners so the broad crown is rounded from every approach direction.
static func _add_step(
	surface: SurfaceTool, tree: Transform3D, centre: Vector3, profile: Vector3, color: int
) -> void:
	const OUTLINE := [
		Vector2(-0.45, -1),
		Vector2(0.45, -1),
		Vector2(1, -0.45),
		Vector2(1, 0.45),
		Vector2(0.45, 1),
		Vector2(-0.45, 1),
		Vector2(-1, 0.45),
		Vector2(-1, -0.45),
	]
	var height := profile.y - profile.x
	var bottom := centre + Vector3.UP * profile.x
	var top := bottom + Vector3.UP * height
	for side in OUTLINE.size():
		var a: Vector2 = OUTLINE[side] * profile.z
		var b: Vector2 = OUTLINE[(side + 1) % OUTLINE.size()] * profile.z
		var from := Vector3(a.x, 0.0, a.y)
		var to := Vector3(b.x, 0.0, b.y)
		var normal := (to - from).cross(Vector3.UP).normalized() * -1.0
		_add_polygon(
			surface,
			tree,
			normal,
			[bottom + from, bottom + to, top + to, top + from],
			color,
			tree.origin
		)
		_add_polygon(surface, tree, Vector3.UP, [top, top + from, top + to], color, tree.origin)
		_add_polygon(
			surface, tree, Vector3.DOWN, [bottom, bottom + to, bottom + from], color, tree.origin
		)


## The origin stays at the placement even for a branch: the voxel wind reads it for phase and height.
static func _add_box(
	surface: SurfaceTool, transform: Transform3D, top: Vector3, color: int, origin: Vector3
) -> void:
	# Branch width is a half-extent on X and Z, while top.y is the full height.
	var half_height := top.y * 0.5
	var centre := Vector3.UP * half_height
	var radius := Vector3(top.x, half_height, top.z)
	for normal: Vector3 in [
		Vector3.UP, Vector3.DOWN, Vector3.RIGHT, Vector3.LEFT, Vector3.FORWARD, Vector3.BACK
	]:
		var right := (Vector3.RIGHT if absf(normal.y) > 0.5 else Vector3.UP) * radius
		var up := (Vector3.RIGHT if absf(normal.y) > 0.5 else Vector3.UP).cross(normal) * radius
		var corner := centre + normal * radius
		var points := [
			corner - right - up,
			corner + right - up,
			corner + right + up,
			corner - right + up,
		]
		_add_polygon(surface, transform, normal, points, color, origin)


static func _add_polygon(
	surface: SurfaceTool,
	transform: Transform3D,
	normal: Vector3,
	points: Array,
	palette_column: int,
	origin: Vector3
) -> void:
	var shade := 0.90 + maxf(normal.y, 0.0) * 0.10
	surface.set_normal(transform.basis * normal)
	surface.set_color(Color(shade, shade, shade))
	surface.set_uv(Vector2(0.10, palette_column))
	surface.set_custom(0, Color(origin.x, origin.y, origin.z))
	for index in range(1, points.size() - 1):
		for point: Vector3 in [points[0], points[index], points[index + 1]]:
			surface.add_vertex(transform * point)
