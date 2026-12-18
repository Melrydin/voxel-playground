shader_type spatial;
// The river and the puddles, drawn opaque over the voxel water surface. Every voxel cell gets
// one ripple value from noise that drifts along the flow map (RG direction, B speed, A foam);
// two copies half a cycle apart fade into each other, so the drift never tears the pattern.
// Still water has no current and shows the sky by fresnel, like the puddles in ref2.

uniform sampler2D flow_map : filter_linear, repeat_disable;
uniform float map_size_m = 100.0;
uniform float voxel_size = 0.05;
// Metres per second at full speed.
uniform float flow_speed = 0.6;
uniform float cycle_seconds = 2.0;
uniform vec3 foam_color : source_color = vec3(0.81, 0.89, 0.92);
uniform vec3 sky_color : source_color = vec3(0.62, 0.77, 0.88);

varying vec3 world_position;
#ifdef TERRAIN_COLOR8
// No UV stream: COLOR.a holds the palette column / 255, as in voxel.gdshader.
varying flat float palette_column;
#define MATERIAL_COLUMN palette_column
#else
#define MATERIAL_COLUMN UV.y
#endif

#include "res://addons/voxel_playground/voxel/shaders/voxel_common.gdshaderinc"

float hash(vec2 cell) {
	return fract(sin(dot(cell, vec2(127.1, 311.7))) * 43758.5453);
}

float value_noise(vec2 point) {
	vec2 base = floor(point);
	vec2 blend = smoothstep(0.0, 1.0, fract(point));
	float bottom = mix(hash(base), hash(base + vec2(1.0, 0.0)), blend.x);
	float top = mix(hash(base + vec2(0.0, 1.0)), hash(base + vec2(1.0, 1.0)), blend.x);
	return mix(bottom, top, blend.y);
}

// Ripples a few voxels long, stretched along the flow.
float ripple(vec2 cell, vec2 direction, float phase, float drift) {
	vec2 across = vec2(-direction.y, direction.x);
	vec2 point = vec2(dot(cell, across) * 0.7, dot(cell, direction) * 0.3);
	return value_noise(point - vec2(0.0, phase * drift));
}

void vertex() {
	world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
#ifdef TERRAIN_COLOR8
	palette_column = round(COLOR.a * 255.0);
#endif
}

void fragment() {
	vec2 cell = floor(world_position.xz / voxel_size);
	vec4 flow = texture(flow_map, (cell + 0.5) * voxel_size / map_size_m);
	vec2 direction = normalize(flow.rg * 2.0 - 1.0 + vec2(0.0, 0.0001));
	float speed = flow.b;
	float drift = speed * flow_speed * cycle_seconds / voxel_size * 0.15;
	float time = TIME / cycle_seconds;
	float phase_a = fract(time);
	float phase_b = fract(time + 0.5);
	float weight = abs(phase_a - 0.5) * 2.0;
	float wave = mix(
		ripple(cell, direction, phase_a, drift),
		ripple(cell + 17.0, direction, phase_b, drift),
		weight
	);
	// Like voxel.gdshader: each cube keeps its own brightness, so the water reads as voxels.
	float grain = hash(cell) * 2.0 - 1.0;
	vec3 color = palette_color(MATERIAL_COLUMN) * COLOR.rgb * (0.75 + 0.55 * wave * wave + 0.08 * grain);
	color += vec3(0.08, 0.1, 0.12) * smoothstep(0.82, 0.95, wave) * speed;
	float churn = value_noise(cell * 0.5 + vec2(0.0, -TIME * 2.0 * speed));
	float foam = smoothstep(0.45, 0.85, flow.a * (0.55 + 0.6 * churn));
	color = mix(color, foam_color, foam);
	float still = 1.0 - smoothstep(0.0, 0.05, speed);
	float fresnel = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
	color = mix(color, sky_color * (0.9 + 0.2 * wave), still * (0.45 + 0.5 * fresnel));
	ALBEDO = color;
	ROUGHNESS = mix(0.25, 0.08, still);
	SPECULAR = 0.5;
	METALLIC = 0.0;
}
