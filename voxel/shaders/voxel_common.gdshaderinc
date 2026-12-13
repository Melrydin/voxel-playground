// Shared by voxel.gdshader and creature.gdshader: each cube's own brightness from a hash of
// its cell, so faces merged across several cubes still show every cube.

uint hash_cell(ivec3 cell) {
	uvec3 bits = uvec3(cell);
	uint value = (bits.x * 73856093u) ^ (bits.y * 19349663u) ^ (bits.z * 83492791u);
	value = (value ^ (value >> 13u)) * 1274126177u;
	return value ^ (value >> 16u);
}

// The vertex colour scaled by the cell's random brightness; variation is UV.x.
vec3 cell_color(vec3 color, float variation, ivec3 cell) {
	float random = float(hash_cell(cell) & 65535u) / 65535.0;
	// The CPU used to scale the sRGB value; in linear space that is roughly the 2.2nd power.
	float brightness = pow(max(1.0 + variation * (random * 2.0 - 1.0), 0.0), 2.2);
	return color * brightness;
}
