class_name TerrainRingLog
extends RefCounted
## Plans the terrain ring tiles for the experimental --terrain-rings option and logs the tile and
## base-cell counts per level, but only when the focus enters another base tile or the zoom changes,
## and only when the counts differ from the last line.

var _cell := Vector2i(-1, -1)
var _zoom := -1
var _summary := ""


## `focus` and `area` are in metres, `zoom` is the camera distance in metres.
func update(params: WorldParams, focus: Vector2, area: Rect2, zoom: float) -> void:
	if params == null or params.terrain_rings <= 0:
		return
	var scale := 1.0 / params.voxel_size
	var focus_voxels := focus * scale
	var cell := Vector2i((focus_voxels / TerrainRings.BASE_TILE_VOXELS).floor())
	var rounded_zoom := roundi(zoom)
	if cell == _cell and rounded_zoom == _zoom:
		return
	_cell = cell
	_zoom = rounded_zoom
	var view := Rect2(area.position * scale, area.size * scale)
	var tiles := TerrainRings.tiles(focus_voxels, view, params.world_size(), params.terrain_rings)
	var summary := (
		"tiles per level %s, base cells %s"
		% [
			TerrainRings.tiles_per_level(tiles, params.terrain_rings),
			TerrainRings.cells_per_level(tiles, params.terrain_rings),
		]
	)
	if summary != _summary:
		_summary = summary
		Log.info("%s (zoom %d m)" % [summary, rounded_zoom], "TerrainRings")
