shader_type spatial;
// Animals from voxel assets on a MultiMesh: INSTANCE_CUSTOM.r is the gait phase (0..1),
// .g the speed in m/s, .b the animal's own brightness seed. Everything below leg_top_m is a
// leg and swings back and forth, the diagonal pairs in opposite step, more at the hoof than at
// the hip.

#include "res://addons/voxel_playground/voxel/shaders/voxel_common.gdshaderinc"
#include "res://addons/voxel_playground/voxel/shaders/weather_surface.gdshaderinc"

uniform float voxel_size = 0.05;
uniform float leg_top_m = 0.4;
// Metres a hoof swings at full walking speed.
uniform float leg_swing = 0.06;
// Speed in m/s at which the legs swing fully.
uniform float full_swing_speed = 0.3;

// The cell hash reads the unswung model-space position, so a swinging leg keeps its cubes'
// brightness. Model space, not world space: a sheep turned by any angle keeps its cubes.
varying vec3 model_position;
varying vec3 model_normal;
varying vec3 weather_position;
varying vec3 weather_normal;
// A seed per animal instead of its position: a walking animal's position changes every few
// centimetres and would re-roll every cube's brightness.
varying flat int seed;

void vertex() {
	model_position = VERTEX;
	model_normal = NORMAL;
	weather_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	weather_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	seed = int(INSTANCE_CUSTOM.b + 0.5);
	if (VERTEX.y < leg_top_m) {
		float side = VERTEX.x * VERTEX.z > 0.0 ? 3.14159265 : 0.0;
		float strength = clamp(INSTANCE_CUSTOM.g / full_swing_speed, 0.0, 1.0);
		float reach = 1.0 - VERTEX.y / leg_top_m;
		VERTEX.z += sin(INSTANCE_CUSTOM.r * TAU + side) * strength * leg_swing * reach;
	}
}

void fragment() {
	vec3 local = model_position / voxel_size - model_normal * 0.5;
	ivec3 cell = ivec3(floor(local + 0.0001)) + ivec3(seed * 64, 0, 0);
	float wet_surface = surface_wetness(weather_normal);
	ALBEDO = weather_color(cell_color(COLOR.rgb, UV, cell), weather_position, wet_surface);
	ROUGHNESS = 1.0 - 0.6 * wet_surface;
	SPECULAR = 0.4 * wet_surface;
	METALLIC = 0.0;
}
