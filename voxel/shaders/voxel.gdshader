shader_type spatial;
// Vertex colours carry the linear material colour with face shade and AO baked in; UV.x the
// material's brightness variation. Each cube gets its own brightness from a hash of its cell,
// so faces merged across several cubes still show every cube.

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

uint hash_cell(ivec3 cell) {
	uvec3 bits = uvec3(cell);
	uint value = (bits.x * 73856093u) ^ (bits.y * 19349663u) ^ (bits.z * 83492791u);
	value = (value ^ (value >> 13u)) * 1274126177u;
	return value ^ (value >> 16u);
}

void vertex() {
	// The cell hash in fragment() reads these unswayed values, so a swaying crown keeps every
	// cube's brightness instead of flickering.
	world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	instance_origin = MODEL_MATRIX[3].xyz;
	if (wind_sway > 0.0) {
		// Only metres and the instance position go in, so the half-resolution copy and its
		// shadow sway exactly like the full mesh.
		float height = max(VERTEX.y, 0.0) / WIND_REFERENCE_HEIGHT;
		float phase = dot(instance_origin.xz, vec2(0.37, 0.23));
		float gust = sin(TIME * 1.3 + phase) * 0.7 + sin(TIME * 2.9 + phase * 1.7) * 0.3;
		vec3 offset = vec3(WIND_DIRECTION.x, 0.0, WIND_DIRECTION.y) * wind_sway * height * height * gust;
		VERTEX += transpose(mat3(MODEL_MATRIX)) * offset;
	}
}

void fragment() {
	vec3 local = (world_position - instance_origin) / voxel_size - world_normal * 0.5;
	ivec3 cell = ivec3(floor(local + 0.0001)) + ivec3(round(instance_origin / voxel_size));
	float random = float(hash_cell(cell) & 65535u) / 65535.0;
	// The CPU used to scale the sRGB value; in linear space that is roughly the 2.2nd power.
	float brightness = pow(max(1.0 + UV.x * (random * 2.0 - 1.0), 0.0), 2.2);
	vec3 color = COLOR.rgb * brightness;
	ALBEDO = color;
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
	METALLIC = 0.0;
	EMISSION = color * emission_energy;
}
