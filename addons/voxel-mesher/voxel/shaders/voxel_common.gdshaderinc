// Shared by voxel.gdshader, creature.gdshader and water.gdshader: material colours from the
// season palette, and each cube's own brightness from a hash of its cell, so faces merged
// across several cubes still show every cube.

// 256 × 4, linear: column = material id, row = spring, summer, autumn, winter.
global uniform sampler2D voxel_palette : filter_nearest;
// 0 spring, 1 summer, 2 autumn, 3 winter, wrapping at 4; between two seasons the rows blend.
global uniform float season;
global uniform float snow_cover;

const vec3 SNOW_COLOR = vec3(0.92, 0.94, 0.97);

uint hash_cell(ivec3 cell) {
	uvec3 bits = uvec3(cell);
	uint value = (bits.x * 73856093u) ^ (bits.y * 19349663u) ^ (bits.z * 83492791u);
	value = (value ^ (value >> 13u)) * 1274126177u;
	return value ^ (value >> 16u);
}

// The material's colour for the current season in rgb and its brightness variation in a (the
// same in every season); the id is a palette column.
vec4 palette_entry(float id) {
	float wrapped = mod(season, 4.0);
	float row_a = floor(wrapped);
	int column = int(id + 0.5);
	vec4 entry_a = texelFetch(voxel_palette, ivec2(column, int(row_a)), 0);
	vec3 color_b = texelFetch(voxel_palette, ivec2(column, int(mod(row_a + 1.0, 4.0))), 0).rgb;
	return vec4(mix(entry_a.rgb, color_b, wrapped - row_a), entry_a.a);
}

// The material's colour for the current season; the id is UV.y.
vec3 palette_color(float id) {
	return palette_entry(id).rgb;
}

// The cell's random brightness around 1 for a material's variation.
float cell_brightness(float variation, ivec3 cell) {
	float random = float(hash_cell(cell) & 65535u) / 65535.0;
	// The CPU used to scale the sRGB value; in linear space that is roughly the 2.2nd power.
	return pow(max(1.0 + variation * (random * 2.0 - 1.0), 0.0), 2.2);
}

// The palette colour times the vertex colour's shade, scaled by the cell's random brightness;
// variation is UV.x, the material id UV.y.
vec3 cell_color(vec3 shade, vec2 material, ivec3 cell) {
	return palette_color(material.y) * shade * cell_brightness(material.x, cell);
}

// Snow lies on a share of the upward faces that grows with snow_cover; the high hash bits
// pick the cells, independent of the brightness in the low bits.
vec3 snowed(vec3 color, vec3 shade, vec3 normal, ivec3 cell) {
	float random = float(hash_cell(cell) >> 16u) / 65535.0;
	if (normal.y > 0.7 && random < snow_cover) {
		return SNOW_COLOR * shade;
	}
	return color;
}
