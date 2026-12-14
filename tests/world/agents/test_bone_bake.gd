extends GutTest
## The baked texture replaces Skeleton3D and AnimationPlayer for whole towns; a wrong matrix
## convention flings vertices metres away, a wrong bone index tears a limb off.

const MAN := preload("res://assets/characters/villager_man.glb")

var baked: BakedVillager


func before_all() -> void:
	baked = BoneBake.bake(MAN, 30)


func _matrix(bone: int, row: int) -> Transform3D:
	var image := baked.bones.get_image()
	var rows: Array[Color] = []
	for part in 3:
		rows.append(image.get_pixel(bone * 3 + part, row))
	return Transform3D(
		Vector3(rows[0].r, rows[1].r, rows[2].r),
		Vector3(rows[0].g, rows[1].g, rows[2].g),
		Vector3(rows[0].b, rows[1].b, rows[2].b),
		Vector3(rows[0].a, rows[1].a, rows[2].a)
	)


func _posed_bounds(row: int) -> AABB:
	var arrays := baked.mesh.surface_get_arrays(0)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var bone_of: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var bounds := AABB(_matrix(int(bone_of[0].x), row) * vertices[0], Vector3.ZERO)
	for index in vertices.size():
		bounds = bounds.expand(_matrix(int(bone_of[index].x), row) * vertices[index])
	return bounds


func test_bake_has_all_clips_and_bones() -> void:
	assert_eq(baked.clips.keys().size(), 5)
	for clip in ["idle", "walk", "run", "wave", "work"]:
		assert_has(baked.clips, clip)
	assert_eq(baked.bones.get_width(), 60)
	var walk: Vector3i = baked.clips["walk"]
	assert_eq(walk.y, 30, "one second of walk at 30 fps")
	var last := 0
	for clip: String in baked.clips:
		var rows: Vector3i = baked.clips[clip]
		last = maxi(last, rows.x + rows.y)
	assert_eq(baked.bones.get_height(), last)


## The idle pose must stand where the model stands: a body 1.8 m tall on the ground.
func test_idle_pose_keeps_the_body_in_place() -> void:
	var idle: Vector3i = baked.clips["idle"]
	var posed := _posed_bounds(idle.x)
	var rest := baked.mesh.get_aabb()
	assert_almost_eq(posed.size.y, rest.size.y, 0.15)
	assert_almost_eq(posed.position.y, rest.position.y, 0.1)
	assert_almost_eq(posed.get_center().x, rest.get_center().x, 0.1)


func test_walk_moves_the_legs() -> void:
	var walk: Vector3i = baked.clips["walk"]
	var leg := 15
	var first := _matrix(leg, walk.x)
	var half := _matrix(leg, walk.x + walk.y / 2)
	assert_gt(first.origin.distance_to(half.origin) + (first.basis.z - half.basis.z).length(), 0.05)


func test_every_vertex_has_a_bone_index_below_20() -> void:
	var bone_of: PackedVector2Array = baked.mesh.surface_get_arrays(0)[Mesh.ARRAY_TEX_UV]
	assert_gt(bone_of.size(), 1000)
	for value in bone_of:
		assert_true(value.x >= 0.0 and value.x < 20.0 and value.x == floorf(value.x), str(value))
		if not (value.x >= 0.0 and value.x < 20.0):
			return


func test_crowd_mesh_preserves_rigid_bones_at_lower_detail() -> void:
	var coarse := baked.crowd_mesh as ArrayMesh
	assert_not_null(coarse)
	if coarse == null:
		return
	var full := baked.mesh as ArrayMesh
	assert_lt(coarse.surface_get_array_index_len(0), full.surface_get_array_index_len(0) * 0.15)
	assert_almost_eq(coarse.get_aabb().size.y, full.get_aabb().size.y, 0.21)
	var arrays := coarse.surface_get_arrays(0)
	var bones: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	# The crowd mesh stores UVs at 16 bits, so a bone reads back slightly off its integer.
	# villager.gdshader rounds with int(UV.x + 0.5); the test reads it the same way.
	for vertex in range(0, indices.size(), 3):
		var raw := bones[indices[vertex]].x
		var bone := floori(raw + 0.5)
		assert_almost_eq(raw, float(bone), 0.01)
		assert_between(bone, 0, 19)
		assert_eq(floori(bones[indices[vertex + 1]].x + 0.5), bone)
		assert_eq(floori(bones[indices[vertex + 2]].x + 0.5), bone)
