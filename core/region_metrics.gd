@tool
class_name RegionMetrics
extends RefCounted

const SURFACES := ["opaque", "emissive", "water"]
const PHASES := ["columns_ms", "meshing_ms", "mesh_ms", "assets_ms", "spawn_ms"]


static func describe(terrain: Dictionary) -> Dictionary:
	var report := _empty_report()
	var directions := PackedInt32Array([0, 0, 0, 0, 0, 0])
	for surface: String in SURFACES:
		var arrays: Array = terrain.get(surface, [])
		if arrays.is_empty():
			continue
		var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		var counts: Array = report.directions_by_surface[surface]
		for index in range(0, normals.size(), 4):
			counts[_direction(normals[index])] += 1
		for axis in directions.size():
			directions[axis] += counts[axis]
		var count := normals.size() >> 2
		report.surfaces[surface] = count
		report.quad_count += count
		report.array_bytes += _payload_bytes(arrays)
	report.directions = directions
	return report


static func summarize(records: Array[Dictionary]) -> Dictionary:
	var report := _empty_report()
	report.spawned = records.size()
	var directions := [0, 0, 0, 0, 0, 0]
	for record in records:
		report.quad_count += record.quad_count
		report.array_bytes += record.array_bytes
		for surface: String in SURFACES:
			report.surfaces[surface] += record.surfaces[surface]
			var counts: Array = report.directions_by_surface[surface]
			for index in directions.size():
				var count: int = record.directions_by_surface[surface][index]
				counts[index] += count
				directions[index] += count
	report.directions = directions
	for phase: String in PHASES:
		var values := PackedFloat64Array()
		for record in records:
			values.append(record[phase])
		report[phase] = RenderSamples.distribution(values)
	return report


static func _empty_report() -> Dictionary:
	var by_surface := {}
	for surface: String in SURFACES:
		by_surface[surface] = [0, 0, 0, 0, 0, 0]
	return {
		"quad_count": 0,
		"array_bytes": 0,
		"surfaces": {"opaque": 0, "emissive": 0, "water": 0},
		"directions_by_surface": by_surface,
	}


## VoxelMesher.FACES order: +X, -X, +Y, -Y, +Z, -Z.
static func _direction(normal: Vector3) -> int:
	if normal.x != 0.0:
		return int(normal.x < 0.0)
	if normal.y != 0.0:
		return 2 + int(normal.y < 0.0)
	return 4 + int(normal.z < 0.0)


## Uncompressed arrays handed to the main thread, before Godot packs the GPU mesh.
static func _payload_bytes(arrays: Array) -> int:
	var uvs: PackedVector2Array = (
		arrays[Mesh.ARRAY_TEX_UV] if arrays[Mesh.ARRAY_TEX_UV] != null else PackedVector2Array()
	)
	return (
		arrays[Mesh.ARRAY_VERTEX].size() * 12
		+ arrays[Mesh.ARRAY_NORMAL].size() * 12
		+ arrays[Mesh.ARRAY_COLOR].size() * 16
		+ uvs.size() * 8
		+ arrays[Mesh.ARRAY_INDEX].size() * 4
	)
