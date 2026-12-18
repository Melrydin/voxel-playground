@tool
extends EditorPlugin
## Registers the addon's shader globals in the editor, so scenes preview correctly before the
## first run; at runtime WorldGenerator._ready() calls ShaderGlobals.ensure() instead.


func _enter_tree() -> void:
	ShaderGlobals.ensure()
