#[versions]
packed = "#define PACKED_QUADS";
expanded = "";
arena = "#define PACKED_QUADS\n#define QUAD_ARENA";
// Diagnostic only, not a game path: this variant fails Vulkan validation under Godot 4.8 (shaderDrawParameters is off).
multi_draw = "#define PACKED_QUADS\n#define QUAD_ARENA\n#define QUAD_DRAW_ID\n#extension GL_ARB_shader_draw_parameters : enable";

#[vertex]
#version 450
VERSION_DEFINES

#ifdef PACKED_QUADS
layout(std430, set = 0, binding = 0) restrict readonly buffer Quads {
	uvec2 records[];
} quads;

// VoxelMesher.FACES: normal, u axis (width) and v axis (height) per direction.
const vec3 NORMALS[6] = vec3[6](
	vec3(1, 0, 0), vec3(-1, 0, 0), vec3(0, 1, 0), vec3(0, -1, 0), vec3(0, 0, 1), vec3(0, 0, -1));
const vec3 U_AXES[6] = vec3[6](
	vec3(0, 0, 1), vec3(0, 1, 0), vec3(1, 0, 0), vec3(0, 0, 1), vec3(0, 1, 0), vec3(1, 0, 0));
const vec3 V_AXES[6] = vec3[6](
	vec3(0, 1, 0), vec3(0, 0, 1), vec3(0, 0, 1), vec3(1, 0, 0), vec3(1, 0, 0), vec3(0, 1, 0));
const float AO_CURVE[4] = float[4](0.45, 0.65, 0.83, 1.0);
#else
layout(location = 0) in vec3 position;
layout(location = 1) in float ambient_occlusion;
layout(location = 2) in uvec2 material_direction;
#endif

layout(push_constant, std430) uniform Params {
	mat4 view_projection;
#ifdef QUAD_ARENA
	uvec4 draw_args; // base metadata index
#else
	vec4 origin_size; // chunk origin in metres, voxel size
#endif
	vec4 options; // white vertex shade, diagnostics, season
} params;

layout(location = 0) out vec3 local_position;
layout(location = 1) out float ao;
layout(location = 2) flat out uvec2 material_face;

#ifdef QUAD_ARENA
struct DrawEntry {
	vec4 origin_size;
	uvec4 data; // base rectangle, direction, flags, reserved
};
layout(std430, set = 0, binding = 1) restrict readonly buffer Draws {
	DrawEntry entries[];
} draws;
layout(location = 3) flat out vec4 chunk_origin_size;
layout(location = 4) flat out uint white_shade;
#endif

#ifdef PACKED_QUADS
vec3 decode_position(uint word, uint face, uint corner) {
	vec3 cell = vec3(word & 31u, (word >> 5) & 31u, (word >> 10) & 31u);
	float width = float(((word >> 15) & 31u) + 1u);
	float height = float(((word >> 20) & 31u) + 1u);
	vec3 u_axis = U_AXES[face];
	vec3 v_axis = V_AXES[face];

	// The low u and v edges are half a voxel from the face centre.
	vec3 low = cell + (vec3(1.0) + NORMALS[face] - u_axis - v_axis) * 0.5;
	return low + (corner == 1u || corner == 2u ? u_axis * width : vec3(0.0))
		+ (corner >= 2u ? v_axis * height : vec3(0.0));
}
#endif

void main() {
#ifdef QUAD_ARENA
	uint draw_index = params.draw_args.x;
#ifdef QUAD_DRAW_ID
	draw_index += uint(gl_DrawIDARB);
#endif
	DrawEntry draw = draws.entries[draw_index];
	vec4 origin_size = draw.origin_size;
	uint base_record = draw.data.x;
	chunk_origin_size = origin_size;
	white_shade = draw.data.z & 1u;
	bool white = white_shade != 0u;
#else
	vec4 origin_size = params.origin_size;
	uint base_record = 0u;
	bool white = params.options.x > 0.0;
#endif
#ifdef PACKED_QUADS
	uvec2 record = quads.records[base_record + uint(gl_InstanceIndex)];
	uint face = (record.x >> 25) & 7u;
	// Rotate the shared index pattern by one corner to move the diagonal.
	uint corner = (uint(gl_VertexIndex) + ((record.x >> 28) & 1u)) & 3u;
	uint level = (record.y >> (8u + 2u * corner)) & 3u;
	local_position = decode_position(record.x, face, corner);
	ao = white ? 1.0 : AO_CURVE[level];
	material_face = uvec2(record.y & 255u, face);
#else
	local_position = position;
	ao = ambient_occlusion;
	material_face = material_direction;
#endif
	gl_Position = params.view_projection * vec4(origin_size.xyz + local_position * origin_size.w, 1.0);
	// Godot Projection provides OpenGL clip coordinates; the offscreen RD uses an inverted Y and 0..1 depth.
	gl_Position.y = -gl_Position.y;
	gl_Position.z = (gl_Position.z + gl_Position.w) * 0.5;
}

#[fragment]
#version 450
VERSION_DEFINES

layout(push_constant, std430) uniform Params {
	mat4 view_projection;
#ifdef QUAD_ARENA
	uvec4 draw_args;
#else
	vec4 origin_size;
#endif
	vec4 options;
} params;

layout(set = 1, binding = 0) uniform sampler2D season_palette;
layout(location = 0) in vec3 local_position;
layout(location = 1) in float ao;
layout(location = 2) flat in uvec2 material_face;
#ifdef QUAD_ARENA
layout(location = 3) flat in vec4 chunk_origin_size;
layout(location = 4) flat in uint white_shade;
#endif
layout(location = 0) out vec4 frag_color;

const vec3 NORMALS[6] = vec3[6](
	vec3(1, 0, 0), vec3(-1, 0, 0), vec3(0, 1, 0), vec3(0, -1, 0), vec3(0, 0, 1), vec3(0, 0, -1));
const float SHADES[6] = float[6](0.82, 0.82, 1.0, 0.5, 0.72, 0.72);

// Match voxel_common.gdshaderinc. The palette is linear and its alpha carries variation.
uint hash_cell(ivec3 cell) {
	uvec3 bits = uvec3(cell);
	uint value = (bits.x * 73856093u) ^ (bits.y * 19349663u) ^ (bits.z * 83492791u);
	value = (value ^ (value >> 13u)) * 1274126177u;
	return value ^ (value >> 16u);
}

vec4 palette_entry(int column) {
	float season = mod(params.options.z, 4.0);
	int row = int(floor(season));
	vec4 entry = texelFetch(season_palette, ivec2(column, row), 0);
	vec3 next = texelFetch(season_palette, ivec2(column, (row + 1) % 4), 0).rgb;
	return vec4(mix(entry.rgb, next, fract(season)), entry.a);
}

void main() {
	uint column = material_face.x;
	uint face = material_face.y;
	if (params.options.y > 0.0) {
		frag_color = vec4(float(column), float(face), ao, gl_FragCoord.z);
		return;
	}

#ifdef QUAD_ARENA
	vec4 origin_size = chunk_origin_size;
	bool white = white_shade != 0u;
#else
	vec4 origin_size = params.origin_size;
	bool white = params.options.x > 0.0;
#endif
	// Interpolate in chunk-local voxel units, then offset towards the source voxel and hash in world cells.
	ivec3 cell = ivec3(floor(local_position - NORMALS[face] * 0.5 + 0.0001))
		+ ivec3(round(origin_size.xyz / origin_size.w));
	vec4 entry = palette_entry(int(column));
	float random = float(hash_cell(cell) & 65535u) / 65535.0;
	float brightness = pow(max(1.0 + entry.a * (random * 2.0 - 1.0), 0.0), 2.2);
	float shade = white ? 1.0 : SHADES[face] * ao;
	frag_color = vec4(entry.rgb * shade * brightness, 1.0);
}
