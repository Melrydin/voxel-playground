@tool
class_name TerrainAttributes
extends RefCounted
## The colour8 terrain variant: the vertex colour keeps the face shade as grey and carries the
## world palette column in its alpha (column / 255), so the UV stream can go. The shaders read
## the column back with round(COLOR.a * 255.0).

const MAX_COLUMN := 255


static func encode(shade: float, column: int) -> Color:
	return Color(shade, shade, shade, float(clampi(column, 0, MAX_COLUMN)) / MAX_COLUMN)


## A copy of every surface without UV; the sources stay untouched.
static func convert_all(surfaces: Dictionary) -> Dictionary:
	var converted := {}
	for surface_name: String in surfaces:
		# Qualified, as GDScript's own convert() would win inside the class.
		converted[surface_name] = TerrainAttributes.convert(surfaces[surface_name])
	return converted


static func convert(surface: Array) -> Array:
	if surface.is_empty():
		return []
	var copy := surface.duplicate()
	var colors: PackedColorArray = surface[Mesh.ARRAY_COLOR]
	var uvs: PackedVector2Array = surface[Mesh.ARRAY_TEX_UV]
	var packed := PackedColorArray()
	packed.resize(colors.size())
	for index in colors.size():
		var shade := colors[index]
		packed[index] = Color(shade.r, shade.g, shade.b, encode(0.0, roundi(uvs[index].y)).a)
	copy[Mesh.ARRAY_COLOR] = packed
	copy[Mesh.ARRAY_TEX_UV] = null
	return copy
