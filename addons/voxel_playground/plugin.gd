@tool
extends EditorPlugin
## Registers the addon's shader globals in the editor, so scenes preview correctly before the
## first run; at runtime WorldGenerator._ready() calls ShaderGlobals.ensure() instead.

var _exporter := preload("res://addons/voxel_playground/asset_export.gd").new()


func _enter_tree() -> void:
	ShaderGlobals.ensure()
	add_export_plugin(_exporter)


func _exit_tree() -> void:
	remove_export_plugin(_exporter)
