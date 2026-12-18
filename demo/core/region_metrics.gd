@tool
class_name RegionMetrics
extends RefCounted
## Summarizes the per-region metrics records the WorldStreamer collects while measuring;
## the records themselves come from RegionBuild.describe_metrics in the addon.

const PHASES := ["columns_ms", "meshing_ms", "mesh_ms", "assets_ms", "spawn_ms"]
const SURFACES := RegionBuild.SURFACES


static func summarize(records: Array[Dictionary]) -> Dictionary:
	var report := RegionBuild.describe_metrics({})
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
