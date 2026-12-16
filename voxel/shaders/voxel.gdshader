shader_type spatial;
// Vertex colours carry face shade and AO as grey (white for glowing faces); UV.x is the
// material's brightness variation and UV.y its id in the season palette. Each cube gets its own
// brightness from a hash of its cell, so faces merged across several cubes still show every cube.
// With TERRAIN_COLOR8 (a material built by WorldMaterials) there is no UV stream: COLOR.a holds the
// palette column / 255 and the variation comes from the palette's alpha.

uniform float emission_energy = 0.0;
uniform float voxel_size = 0.05;
// Metres the crown of a 5 m tree sways; 0 for the ground and the cabin.
uniform float wind_sway = 0.0;

const float WIND_REFERENCE_HEIGHT = 5.0;
const vec2 WIND_DIRECTION = vec2(0.8, 0.6);

varying vec3 world_position;
varying vec3 world_normal;
// Cells are counted from the instance origin, so a half-resolution copy placed at an odd voxel
// still has its cells on its own grid; the origin offset keeps instances apart.
varying flat vec3 instance_origin;
#ifdef TERRAIN_COLOR8
varying flat float palette_column;
#endif

#include "res://voxel/shaders/voxel_common.gdshaderinc"
#include "res://voxel/shaders/weather_surface.gdshaderinc"

void vertex() {
	// The cell hash in fragment() reads these unswayed values, so a swaying crown keeps every
	// cube's brightness instead of flickering.
	world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	instance_origin = MODEL_MATRIX[3].xyz;
	float height_above_root = VERTEX.y;
#ifdef FOREST_PROXY
	instance_origin = (MODEL_MATRIX * vec4(CUSTOM0.xyz, 1.0)).xyz;
	height_above_root = VERTEX.y - CUSTOM0.y;
#endif
#ifdef TERRAIN_COLOR8
	palette_column = round(COLOR.a * 255.0);
#endif
	float sway = wind_sway * wind_strength;
	if (sway > 0.0) {
		// Only metres and the instance position go in, so the half-resolution copy and its
		// shadow sway exactly like the full mesh.
		float height = max(height_above_root, 0.0) / WIND_REFERENCE_HEIGHT;
		float phase = dot(instance_origin.xz, vec2(0.37, 0.23));
		float gust_time = TIME + weather_wind_offset;
		float gust = sin(gust_time * 1.3 + phase) * 0.7 + sin(gust_time * 2.9 + phase * 1.7) * 0.3;
		vec3 offset = vec3(WIND_DIRECTION.x, 0.0, WIND_DIRECTION.y) * sway * height * height * gust;
		VERTEX += transpose(mat3(MODEL_MATRIX)) * offset;
	}
}

void fragment() {
	vec3 local = (world_position - instance_origin) / voxel_size - world_normal * 0.5;
	ivec3 cell = ivec3(floor(local + 0.0001)) + ivec3(round(instance_origin / voxel_size));
#ifdef TERRAIN_COLOR8
	vec4 entry = palette_entry(palette_column);
	vec3 color = entry.rgb * COLOR.rgb * cell_brightness(entry.a, cell);
#else
	vec3 color = cell_color(COLOR.rgb, UV, cell);
#endif
	float wet_surface = 0.0;
	if (emission_energy <= 0.0) {
		wet_surface = surface_wetness(world_normal);
		color = weather_color(color, world_position, wet_surface);
		color = snowed(color, COLOR.rgb, world_normal, cell);
	}
	ALBEDO = color;
	ROUGHNESS = 1.0 - 0.6 * wet_surface;
	SPECULAR = 0.4 * wet_surface;
	METALLIC = 0.0;
	EMISSION = color * emission_energy;
}
