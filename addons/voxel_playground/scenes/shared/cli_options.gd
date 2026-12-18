class_name CliOptions
## Command-line options after "--" (`--name=value` or `--flag`) and the shared screenshot
## step, so the world and the asset preview are checked the same way.

const SCREENSHOT_DELAY_FRAMES := 30


static func parse(arguments: PackedStringArray) -> Dictionary:
	var options := {}
	for argument in arguments:
		var parts := argument.trim_prefix("--").split("=", true, 1)
		options[parts[0]] = parts[1] if parts.size() > 1 else ""
	return options


## Waits until shadows and screen-space effects settle, saves the frame, then quits.
static func save_screenshot_and_quit(tree: SceneTree, viewport: Viewport, path: String) -> void:
	for frame in SCREENSHOT_DELAY_FRAMES:
		await tree.process_frame
	var error := viewport.get_texture().get_image().save_png(path)
	VoxelLog.info("screenshot %s → %s" % [path, error_string(error)], "Screenshot")
	tree.quit()
