#[vertex]
#version 450

// One instance per packed rectangle (QuadCodec, two 32-bit words), six vertices per instance:
// draw with vertex_count 6 and instance_count = record count.

layout(std430, set = 0, binding = 0) restrict readonly buffer Quads {
	uvec2 records[];
} quads;

layout(push_constant, std430) uniform Params {
	mat4 view_projection;
	vec3 chunk_origin; // chunk corner in world units
	float voxel_size;
} params;

layout(location = 0) out vec3 shade;
layout(location = 1) flat out uint column;

// VoxelMesher.FACES: normal, u axis (width), v axis (height) and shade per direction.
const vec3 NORMALS[6] = vec3[6](
	vec3(1, 0, 0), vec3(-1, 0, 0), vec3(0, 1, 0), vec3(0, -1, 0), vec3(0, 0, 1), vec3(0, 0, -1));
const vec3 U_AXES[6] = vec3[6](
	vec3(0, 0, 1), vec3(0, 1, 0), vec3(1, 0, 0), vec3(0, 0, 1), vec3(0, 1, 0), vec3(1, 0, 0));
const vec3 V_AXES[6] = vec3[6](
	vec3(0, 1, 0), vec3(0, 0, 1), vec3(0, 0, 1), vec3(1, 0, 0), vec3(1, 0, 0), vec3(0, 1, 0));
const float SHADES[6] = float[6](0.82, 0.82, 1.0, 0.5, 0.72, 0.72);
const float AO_CURVE[4] = float[4](0.45, 0.65, 0.83, 1.0);
const vec2 CORNER_SIGNS[4] = vec2[4](vec2(-1, -1), vec2(1, -1), vec2(1, 1), vec2(-1, 1));
// QuadGeometry.corner_order: the diagonal moves by one corner when the flip bit is set.
const int NORMAL_ORDER[6] = int[6](0, 1, 2, 0, 2, 3);
const int FLIPPED_ORDER[6] = int[6](1, 2, 3, 1, 3, 0);

void main() {
	uvec2 record = quads.records[gl_InstanceIndex];
	uint face = (record.x >> 25) & 7u;
	bool flip = ((record.x >> 28) & 1u) == 1u;
	int corner = flip ? FLIPPED_ORDER[gl_VertexIndex] : NORMAL_ORDER[gl_VertexIndex];

	vec3 cell = vec3(record.x & 31u, (record.x >> 5) & 31u, (record.x >> 10) & 31u);
	float width = float(((record.x >> 15) & 31u) + 1u);
	float height = float(((record.x >> 20) & 31u) + 1u);
	vec3 u_axis = U_AXES[face];
	vec3 v_axis = V_AXES[face];

	// Corners 1 and 2 move along u, 2 and 3 along v, like VoxelMeshArrays.add_rect.
	vec2 signs = CORNER_SIGNS[corner];
	vec3 stretch = vec3(0.0);
	if (corner == 1 || corner == 2) {
		stretch += u_axis * (width - 1.0);
	}
	if (corner >= 2) {
		stretch += v_axis * (height - 1.0);
	}
	vec3 local = cell + vec3(0.5) + NORMALS[face] * 0.5 + (u_axis * signs.x + v_axis * signs.y) * 0.5 + stretch;

	uint level = (record.y >> (8u + 2u * uint(corner))) & 3u;
	shade = vec3(SHADES[face] * AO_CURVE[level]);
	column = record.y & 255u;
	// Scale only after the local decode, so positions stay exact in voxel units.
	gl_Position = params.view_projection * vec4(params.chunk_origin + local * params.voxel_size, 1.0);
}

#[fragment]
#version 450

layout(location = 0) in vec3 shade;
layout(location = 1) flat in uint column;

layout(location = 0) out vec4 frag_color;

void main() {
	// The palette lookup and cell hash join in the comparison tool; the column is kept alive for it.
	frag_color = vec4(shade, 1.0 + float(column) * 0.0);
}
