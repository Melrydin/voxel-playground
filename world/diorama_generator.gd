@tool
class_name DioramaGenerator
extends Node3D
## Builds the whole diorama: voxels from the builders, chunk meshes on worker threads,
## lantern lights. Generated children have no owner, so they are never saved into the scene.

signal generated(stats: Dictionary)

const SHADER := preload("res://voxel/voxel.gdshader")
const WINDOW_EMISSION := 3.0
const LANTERN_COLOR := Color("ffb35c")
## Folders whose scripts shape the meshes; their source is part of the cache key.
const CODE_FOLDERS: Array[String] = [
	"res://voxel", "res://world", "res://assets/recipes", "res://assets/recipes/hall"
]
const CODE_EXCLUDED: Array[String] = ["mesh_cache.gd"]

@export var params: DioramaParams
@export var use_cache: bool = true
@export_tool_button("Neu generieren") var regenerate_action: Callable = regenerate

var _opaque_material: ShaderMaterial
var _emissive_material: ShaderMaterial


func _ready() -> void:
	generate()


func regenerate() -> void:
	generate(true)


func generate(force: bool = false) -> void:
	if params == null:
		params = DioramaParams.new()
	_ensure_materials()
	var start := Time.get_ticks_msec()
	var stats := {"voxels": 0, "from_cache": false}
	var meshes := _load_or_build(force, stats)
	_spawn_chunks(meshes)
	_spawn_lights(HallBuilder.layout(params).lanterns)
	stats.chunks = meshes.size()
	stats.triangles = _count_triangles(meshes)
	stats.seconds = (Time.get_ticks_msec() - start) / 1000.0
	Log.info("diorama ready: %s" % stats, "Generator")
	generated.emit(stats)


static func code_sources() -> PackedStringArray:
	var paths := PackedStringArray()
	for folder in CODE_FOLDERS:
		for file in DirAccess.get_files_at(folder):
			if file.ends_with(".gd") and not CODE_EXCLUDED.has(file):
				paths.append(folder.path_join(file))
	return paths


static func cache_key_for(diorama: DioramaParams) -> String:
	var sources := ""
	for path in code_sources():
		sources += (load(path) as GDScript).source_code
	return "%s_%x" % [diorama.cache_key(), hash(sources)]


func _load_or_build(force: bool, stats: Dictionary) -> Dictionary[Vector3i, ArrayMesh]:
	var cache := MeshCache.new(cache_key_for(params))
	if use_cache and not force and cache.has_all():
		var cached := cache.load_all()
		if not cached.is_empty():
			stats.from_cache = true
			return _by_chunk_key(cached)
	var meshes := _build_meshes(stats)
	if use_cache:
		cache.save_all(_by_chunk_name(meshes))
	return meshes


static func _by_chunk_key(named: Dictionary[String, ArrayMesh]) -> Dictionary[Vector3i, ArrayMesh]:
	var meshes: Dictionary[Vector3i, ArrayMesh] = {}
	for chunk_name in named:
		meshes[MeshCache.key_from_name(chunk_name)] = named[chunk_name]
	return meshes


static func _by_chunk_name(
	meshes: Dictionary[Vector3i, ArrayMesh]
) -> Dictionary[String, ArrayMesh]:
	var named: Dictionary[String, ArrayMesh] = {}
	for key in meshes:
		named[MeshCache.chunk_name(key)] = meshes[key]
	return named


func _ensure_materials() -> void:
	if _opaque_material != null:
		return
	_opaque_material = make_material(0.0)
	_emissive_material = make_material(WINDOW_EMISSION)


static func make_material(emission_energy: float) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = SHADER
	if emission_energy > 0.0:
		material.set_shader_parameter(&"emission_energy", emission_energy)
	return material


func _build_meshes(stats: Dictionary) -> Dictionary[Vector3i, ArrayMesh]:
	var palette := DefaultPalette.build()
	var build_start := Time.get_ticks_msec()
	var grid := build_grid(params, palette)
	stats.voxels = grid.voxel_count()
	stats.build_seconds = (Time.get_ticks_msec() - build_start) / 1000.0
	var mesh_start := Time.get_ticks_msec()
	var meshes := _mesh_grid(grid, palette)
	stats.mesh_seconds = (Time.get_ticks_msec() - mesh_start) / 1000.0
	return meshes


static func build_grid(diorama: DioramaParams, palette: VoxelPalette) -> VoxelGrid:
	var grid := VoxelGrid.new()
	var hall := HallBuilder.layout(diorama)
	TerrainBuilder.build(grid, palette, diorama, hall.path_rect)
	HallBuilder.build(grid, palette, diorama)
	var keepout: Array[Rect2i] = [hall.footprint, hall.path_rect]
	TreeBuilder.build(grid, palette, TreeBuilder.place(diorama, keepout), diorama.world_seed)
	return grid


func _mesh_grid(grid: VoxelGrid, palette: VoxelPalette) -> Dictionary[Vector3i, ArrayMesh]:
	var keys := grid.chunk_keys()
	var results: Array[Dictionary] = []
	results.resize(keys.size())
	var noise_seed := params.world_seed
	var voxel_size := params.voxel_size
	var mesh_one := func(index: int) -> void:
		results[index] = VoxelMesher.build_chunk_arrays(
			grid, palette, keys[index], noise_seed, voxel_size
		)
	var task := WorkerThreadPool.add_group_task(mesh_one, keys.size())
	WorkerThreadPool.wait_for_group_task_completion(task)
	var meshes: Dictionary[Vector3i, ArrayMesh] = {}
	for index in keys.size():
		var mesh := VoxelMesher.build_mesh(results[index], null, null)
		if mesh != null:
			meshes[keys[index]] = mesh
	return meshes


func _container(container_name: String) -> Node3D:
	var container := get_node_or_null(container_name) as Node3D
	if container == null:
		container = Node3D.new()
		container.name = container_name
		add_child(container)
	for child in container.get_children():
		container.remove_child(child)
		child.free()
	return container


func _spawn_chunks(meshes: Dictionary[Vector3i, ArrayMesh]) -> void:
	var container := _container("Chunks")
	var chunk_length := VoxelGrid.CHUNK_SIZE * params.voxel_size
	for key in meshes:
		var instance := MeshInstance3D.new()
		instance.name = MeshCache.chunk_name(key)
		instance.mesh = meshes[key]
		instance.position = Vector3(key) * chunk_length
		for surface in instance.mesh.get_surface_count():
			var is_glow: bool = instance.mesh.surface_get_name(surface) == "emissive"
			instance.set_surface_override_material(
				surface, _emissive_material if is_glow else _opaque_material
			)
		container.add_child(instance)


func _spawn_lights(lanterns: Array[Vector3i]) -> void:
	var container := _container("Lights")
	for lantern in lanterns:
		var light := OmniLight3D.new()
		light.light_color = LANTERN_COLOR
		light.light_energy = 1.5
		light.omni_range = 4.0
		light.shadow_enabled = true
		light.position = (Vector3(lantern) + Vector3(0.5, 0.5, 0.5)) * params.voxel_size
		container.add_child(light)


static func _count_triangles(meshes: Dictionary[Vector3i, ArrayMesh]) -> int:
	var total := 0
	for mesh: ArrayMesh in meshes.values():
		for surface in mesh.get_surface_count():
			total += mesh.surface_get_array_index_len(surface) / 3
	return total
