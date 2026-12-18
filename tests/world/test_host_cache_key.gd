extends GutTest
## The terrain cache key must cover the host's own map code — the params script plus every .gd
## in its folder tree (WorldGenerator.host_code_sources) — or an edit to the map would serve
## stale cached terrain meshes after a restart. The sources are re-read from disk, so the test
## edits the files and hashes again.

const ROOT := "user://host_cache_key_test"
const PARAMS_SOURCE := """
extends WorldParams


func world_size() -> int:
	return 64


func create_blueprint() -> WorldBlueprint:
	return load("user://host_cache_key_test/host_blueprint.gd").new()


func cache_suffix() -> String:
	return "_host_test"
"""
const BLUEPRINT_A := """
extends WorldBlueprint


func build_terrain(grid: VoxelGrid, palette: VoxelPalette) -> void:
	var id := palette.id_of(&"meadow_mid")
	for z in 64:
		for x in 64:
			grid.set_voxel(Vector3i(x, 39, z), id)
"""
## Same map, one comment more: only the source changed.
const BLUEPRINT_B := BLUEPRINT_A + "\n# edited\n"


func before_all() -> void:
	DirAccess.make_dir_recursive_absolute(ROOT)


func after_all() -> void:
	_remove_tree(ROOT)


## Two maps with identical parameters but different blueprint code must hash differently.
func test_edited_map_code_changes_the_cache_key() -> void:
	_write_file(ROOT.path_join("host_params.gd"), PARAMS_SOURCE)
	_write_file(ROOT.path_join("host_blueprint.gd"), BLUEPRINT_A)
	var params: WorldParams = load(ROOT.path_join("host_params.gd")).new()
	var key_a := WorldGenerator.cache_key_for(params, "assets", params.palette())
	assert_string_starts_with(key_a, params.cache_key())
	_write_file(ROOT.path_join("host_blueprint.gd"), BLUEPRINT_B)
	var key_b := WorldGenerator.cache_key_for(params, "assets", params.palette())
	assert_ne(key_a, key_b, "an edited blueprint must change the terrain cache key")


## The params script's own source is in the key as well, not only its folder's other files.
## Edited in place: a second file in the folder would change the key on its own.
func test_edited_params_script_changes_the_cache_key() -> void:
	_write_file(ROOT.path_join("host_params.gd"), PARAMS_SOURCE)
	_write_file(ROOT.path_join("host_blueprint.gd"), BLUEPRINT_A)
	var params: WorldParams = load(ROOT.path_join("host_params.gd")).new()
	var key_a := WorldGenerator.cache_key_for(params, "assets", params.palette())
	_write_file(ROOT.path_join("host_params.gd"), PARAMS_SOURCE + "\n# edited\n")
	var key_b := WorldGenerator.cache_key_for(params, "assets", params.palette())
	assert_ne(key_a, key_b, "an edited params script must change the terrain cache key")


## Two maps of one folder with equal parameters and suffix share the folder digest, so only the
## params script's path tells them apart; without it one map loads the other's terrain.
func test_two_maps_in_one_folder_get_different_keys() -> void:
	_write_file(ROOT.path_join("host_params.gd"), PARAMS_SOURCE)
	_write_file(ROOT.path_join("host_params_twin.gd"), PARAMS_SOURCE)
	_write_file(ROOT.path_join("host_blueprint.gd"), BLUEPRINT_A)
	var first := _params("host_params.gd")
	var second := _params("host_params_twin.gd")
	assert_ne(
		WorldGenerator.cache_key_for(first, "assets", first.palette()),
		WorldGenerator.cache_key_for(second, "assets", second.palette())
	)


## The playground's own world type is host code too: its whole folder tree is collected.
func test_host_code_sources_cover_the_params_folder_tree() -> void:
	var overworld := OverworldParams.new()
	var sources := WorldGenerator.host_code_sources(overworld)
	assert_has(sources, "res://demo/world/overworld/overworld_params.gd")
	assert_has(sources, "res://demo/world/overworld/overworld_blueprint.gd")
	assert_has(sources, "res://demo/world/overworld/overworld_terrain.gd")
	var grove: WorldParams = preload("res://tests/world/grove_params.gd").new()
	assert_has(WorldGenerator.host_code_sources(grove), "res://tests/world/grove_params.gd")


## A script built in memory has no folder to scan; scanning "" would hash the wrong files.
func test_script_without_a_path_hashes_no_host_code() -> void:
	var script := GDScript.new()
	script.source_code = "extends WorldParams\n"
	script.reload()
	assert_eq(WorldGenerator.host_code_sources(script.new()).size(), 0)


func _params(file_name: String) -> WorldParams:
	return load(ROOT.path_join(file_name)).new()


static func _write_file(path: String, source: String) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(source)
	file.close()


static func _remove_tree(path: String) -> void:
	for file in DirAccess.get_files_at(path):
		DirAccess.remove_absolute(path.path_join(file))
	for child in DirAccess.get_directories_at(path):
		_remove_tree(path.path_join(child))
	DirAccess.remove_absolute(path)
