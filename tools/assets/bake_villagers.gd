extends SceneTree
## Bakes the rigged villagers for villager.gdshader and writes
## assets/characters/baked/<name>.res. Run after changing a villager .glb:
##   <GODOT> --headless --path <PROJ> -s tools/assets/bake_villagers.gd

const SOURCE_FOLDER := "res://assets/characters"
const BAKED_FOLDER := "res://assets/characters/baked"
const NAMES: Array[String] = ["villager_man", "villager_woman"]
const FPS := 30


func _initialize() -> void:
	DirAccess.make_dir_recursive_absolute(BAKED_FOLDER)
	for villager in NAMES:
		var scene: PackedScene = load(SOURCE_FOLDER.path_join(villager + ".glb"))
		var baked := BoneBake.bake(scene, FPS)
		var path := BAKED_FOLDER.path_join(villager + ".res")
		var error := ResourceSaver.save(baked, path, ResourceSaver.FLAG_COMPRESS)
		if error != OK:
			Log.error("%s: %s" % [path, error_string(error)], "Bake")
			continue
		Log.info(
			"%s: %d frames, %d clips" % [villager, baked.bones.get_height(), baked.clips.size()],
			"Bake"
		)
	quit()
