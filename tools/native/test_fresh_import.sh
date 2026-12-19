#!/usr/bin/env bash
# An existing .godot directory hides crashes during first-time extension discovery.
set -euo pipefail
root=$(realpath "$(dirname "$0")/../..")
host=$(mktemp -d)
trap 'rm -rf -- "$host"' EXIT
mkdir "$host/addons"
cp -R "$root/addons/voxel-mesher" "$host/addons/"
cat > "$host/project.godot" <<'PROJECT'
config_version=5
[editor_plugins]
enabled=PackedStringArray("res://addons/voxel-mesher/plugin.cfg")
PROJECT
cat > "$host/check.gd" <<'SCRIPT'
extends SceneTree

class FlatTerrain:
	extends WorldBlueprint

	func build_terrain(grid: VoxelGrid, palette: VoxelPalette) -> void:
		grid.fill_box(Vector3i.ZERO, Vector3i(31, 0, 31), palette.id_of(&"solid"))


class FlatMap:
	extends WorldParams

	func world_size() -> int:
		return 32

	func create_blueprint() -> WorldBlueprint:
		return FlatTerrain.new()


func _initialize() -> void:
	_check_world.call_deferred()


func _check_world() -> void:
	var scene := load("res://addons/voxel-mesher/scenes/voxel_world.tscn") as PackedScene
	var world := scene.instantiate() as VoxelWorld
	world.params = FlatMap.new()
	var generator := world.get_node("WorldGenerator") as WorldGenerator
	generator.use_cache = false
	generator.obsolete_cache_roots = []
	root.add_child(world)
	var built := int(generator.last_stats.get("terrain_meshes", 0)) > 0
	quit(0 if built and not ClassDB.class_exists(&"OverworldColumnsNative") else 1)
SCRIPT
"${GODOT:-godot}" --headless --path "$host" --import
"${GODOT:-godot}" --headless --path "$host" -s check.gd
