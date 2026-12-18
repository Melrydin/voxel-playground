class_name BoneBake
## Bakes a rigged villager scene for villager.gdshader. The bone tracks are sampled straight
## from the Animation resources and applied to the Skeleton3D by hand, so baking needs no
## scene tree and no AnimationPlayer processing.

const VILLAGER_DETAIL := preload("res://addons/voxel_playground/world/agents/villager_detail.gd")


static func bake(scene: PackedScene, fps: int) -> BakedVillager:
	var root := scene.instantiate()
	var skeleton: Skeleton3D = root.find_children("*", "Skeleton3D", true, false)[0]
	var body: MeshInstance3D = root.find_children("*", "MeshInstance3D", true, false)[0]
	var player: AnimationPlayer = root.find_children("*", "AnimationPlayer", true, false)[0]
	var baked := _bake_meshes(body.mesh as ArrayMesh, fps)
	var bind_bones := _bind_bones(body.skin, skeleton)
	var rows: Array[PackedFloat32Array] = []
	for clip in player.get_animation_list():
		var animation := player.get_animation(clip)
		var frames := maxi(1, roundi(animation.length * fps))
		var loops := 1 if animation.loop_mode != Animation.LOOP_NONE else 0
		baked.clips[String(clip)] = Vector3i(rows.size(), frames, loops)
		for frame in frames:
			_pose(skeleton, animation, float(frame) / fps)
			rows.append(_frame_row(skeleton, body.skin, bind_bones))
	baked.bones = _texture(rows, body.skin.get_bind_count())
	root.free()
	return baked


static func _bake_meshes(source: ArrayMesh, fps: int) -> BakedVillager:
	var baked := BakedVillager.new()
	baked.fps = fps
	var mesh := unskinned_mesh(source, _is_srgb(source))
	baked.mesh = mesh
	baked.crowd_mesh = VILLAGER_DETAIL.build_crowd_mesh(mesh)
	return baked


## The surface's vertices, normals and colours, with each vertex's first bone moved into
## UV.x; the rig's weights are rigid, so the first bone is the only one.
static func unskinned_mesh(skinned: ArrayMesh, srgb_colors: bool) -> ArrayMesh:
	var arrays := skinned.surface_get_arrays(0)
	var colors: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
	if srgb_colors:
		for index in colors.size():
			colors[index] = colors[index].srgb_to_linear()
	var plain := []
	plain.resize(Mesh.ARRAY_MAX)
	plain[Mesh.ARRAY_VERTEX] = arrays[Mesh.ARRAY_VERTEX]
	plain[Mesh.ARRAY_NORMAL] = arrays[Mesh.ARRAY_NORMAL]
	plain[Mesh.ARRAY_COLOR] = colors
	plain[Mesh.ARRAY_TEX_UV] = _first_bones(arrays)
	plain[Mesh.ARRAY_INDEX] = arrays[Mesh.ARRAY_INDEX]
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, plain)
	return mesh


static func _first_bones(arrays: Array) -> PackedVector2Array:
	var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
	var count: int = arrays[Mesh.ARRAY_VERTEX].size()
	var stride := bones.size() / count
	var bone_of := PackedVector2Array()
	bone_of.resize(count)
	for index in count:
		bone_of[index] = Vector2(bones[index * stride], 0.0)
	return bone_of


static func _is_srgb(mesh: Mesh) -> bool:
	var material := mesh.surface_get_material(0) as BaseMaterial3D
	return material != null and material.vertex_color_is_srgb


## The skeleton bone of each skin bind, matched by name: the importer leaves bind_bone unset.
static func _bind_bones(skin: Skin, skeleton: Skeleton3D) -> PackedInt32Array:
	var result := PackedInt32Array()
	for bind in skin.get_bind_count():
		var bone := skin.get_bind_bone(bind)
		result.append(bone if bone >= 0 else skeleton.find_bone(skin.get_bind_name(bind)))
	return result


static func _pose(skeleton: Skeleton3D, animation: Animation, time: float) -> void:
	skeleton.reset_bone_poses()
	for track in animation.get_track_count():
		var bone := skeleton.find_bone(animation.track_get_path(track).get_concatenated_subnames())
		if bone < 0:
			continue
		match animation.track_get_type(track):
			Animation.TYPE_POSITION_3D:
				skeleton.set_bone_pose_position(
					bone, animation.position_track_interpolate(track, time)
				)
			Animation.TYPE_ROTATION_3D:
				skeleton.set_bone_pose_rotation(
					bone, animation.rotation_track_interpolate(track, time)
				)
			Animation.TYPE_SCALE_3D:
				skeleton.set_bone_pose_scale(bone, animation.scale_track_interpolate(track, time))


## Skinning matrix per bind: the bone's posed global transform after the bind's inverse rest.
static func _frame_row(
	skeleton: Skeleton3D, skin: Skin, bind_bones: PackedInt32Array
) -> PackedFloat32Array:
	var globals := global_poses(skeleton)
	var row := PackedFloat32Array()
	for bind in bind_bones.size():
		var matrix := globals[bind_bones[bind]] * skin.get_bind_pose(bind)
		for axis in 3:
			row.append_array(
				[
					matrix.basis.x[axis],
					matrix.basis.y[axis],
					matrix.basis.z[axis],
					matrix.origin[axis]
				]
			)
	return row


## Each bone's posed transform in skeleton space. Skeleton3D only refreshes its own cache
## inside the scene tree, so the chain is multiplied out here.
static func global_poses(skeleton: Skeleton3D) -> Array[Transform3D]:
	var globals: Array[Transform3D] = []
	globals.resize(skeleton.get_bone_count())
	var done := PackedByteArray()
	done.resize(skeleton.get_bone_count())
	for bone in skeleton.get_bone_count():
		_resolve(skeleton, bone, globals, done)
	return globals


static func _resolve(
	skeleton: Skeleton3D, bone: int, globals: Array[Transform3D], done: PackedByteArray
) -> Transform3D:
	if done[bone] == 0:
		var local := Transform3D(
			(
				Basis(skeleton.get_bone_pose_rotation(bone))
				* Basis.from_scale(skeleton.get_bone_pose_scale(bone))
			),
			skeleton.get_bone_pose_position(bone)
		)
		var parent := skeleton.get_bone_parent(bone)
		globals[bone] = local if parent < 0 else _resolve(skeleton, parent, globals, done) * local
		done[bone] = 1
	return globals[bone]


static func _texture(rows: Array[PackedFloat32Array], bind_count: int) -> ImageTexture:
	var data := PackedFloat32Array()
	for row in rows:
		data.append_array(row)
	var image := Image.create_from_data(
		bind_count * 3, rows.size(), false, Image.FORMAT_RGBAF, data.to_byte_array()
	)
	return ImageTexture.create_from_image(image)
