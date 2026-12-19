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

func _initialize() -> void:
	var scene := load("res://addons/voxel-mesher/scenes/voxel_world.tscn") as PackedScene
	quit(0 if scene != null and NativeExtension.is_loaded() else 1)
SCRIPT
"${GODOT:-godot}" --headless --path "$host" --import
"${GODOT:-godot}" --headless --path "$host" -s check.gd
