@tool
class_name TerrainRingLog
extends RefCounted
## Plans the terrain ring tiles for the experimental --terrain-rings option and logs the tile and
## base-cell counts per level. It replans when the focus enters another base tile, the zoom changes
## or the footprint snaps to other base tiles, and logs when that line differs from the last one.

## The `--seam` mode for the ring tiles; the live streamer will read it when it draws them.
var seam_mode: StringName = &"join"
var _cell := Vector2i(-1, -1)
var _zoom := -1
var _footprint := Rect2i()
var _line := ""


## `focus` and `area` are in metres, `zoom` is the camera distance in metres. Returns the line it
## logged, or an empty string when nothing new was worth logging.
func update(params: WorldParams, focus: Vector2, area: Rect2, zoom: float) -> String:
	if params == null or params.terrain_rings <= 0:
		return ""
	var scale := 1.0 / params.voxel_size
	var focus_voxels := focus * scale
	var view := Rect2(area.position * scale, area.size * scale)
	var cell := Vector2i((focus_voxels / TerrainRings.BASE_TILE_VOXELS).floor())
	var map_voxels := params.world_size()
	var footprint := _snap_to_base_tiles(view.intersection(Rect2(0, 0, map_voxels, map_voxels)))
	var rounded_zoom := roundi(zoom)
	if cell == _cell and rounded_zoom == _zoom and footprint == _footprint:
		return ""
	_cell = cell
	_zoom = rounded_zoom
	_footprint = footprint
	var line := _describe(focus_voxels, view, params, rounded_zoom)
	if line == _line:
		return ""
	_line = line
	Log.info(line, "TerrainRings")
	return line


func _describe(focus_voxels: Vector2, view: Rect2, params: WorldParams, zoom: int) -> String:
	var tiles := TerrainRings.tiles(focus_voxels, view, params.world_size(), params.terrain_rings)
	return (
		"tiles per level %s, base cells %s (zoom %d m)"
		% [
			TerrainRings.tiles_per_level(tiles, params.terrain_rings),
			TerrainRings.cells_per_level(tiles, params.terrain_rings),
			zoom,
		]
	)


## An empty clipped footprint snaps to an empty rectangle, a key of its own.
func _snap_to_base_tiles(view: Rect2) -> Rect2i:
	if not view.has_area():
		return Rect2i()
	var base := float(TerrainRings.BASE_TILE_VOXELS)
	var first := Vector2i((view.position / base).floor())
	var last := Vector2i((view.end / base).ceil())
	return Rect2i(first, last - first)
