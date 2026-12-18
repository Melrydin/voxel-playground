extends SceneTree
## Bakes the rigged villagers for villager.gdshader and writes
## assets/characters/baked/<name>.res. Run after changing a villager .glb:
##   <GODOT> --headless --path <PROJ> -s tools/assets/bake_villagers.gd

const SOURCE_FOLDER := "res://assets/characters"
const FPS := 30


func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute(BakedVillager.FOLDER)
	for villager in BakedVillager.BODIES:
		var scene: PackedScene = load(SOURCE_FOLDER.path_join(String(villager) + ".glb"))
		var baked := BoneBake.bake(scene, FPS)
		var path := BakedVillager.path_of(villager)
		var error := ResourceSaver.save(baked, path, ResourceSaver.FLAG_COMPRESS)
		if error != OK:
			VoxelLog.error("%s: %s" % [path, error_string(error)], "Bake")
			continue
		VoxelLog.info(
			"%s: %d frames, %d clips" % [villager, baked.bones.get_height(), baked.clips.size()],
			"Bake"
		)
	quit()
