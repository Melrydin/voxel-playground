shader_type spatial;
// Villagers from a BakedVillager on a MultiMesh. INSTANCE_CUSTOM: r the clip's first row in
// the bone texture, g its frame count, b this villager's time offset in seconds, a the
// playback speed. UV.x of each vertex is its bone; the bone's 3 × 4 skinning matrix is three
// texels in the frame's row.

uniform sampler2D bones : filter_nearest;
uniform float fps = 30.0;

void vertex() {
	float frames = max(INSTANCE_CUSTOM.g, 1.0);
	float frame = INSTANCE_CUSTOM.r + mod(floor((TIME + INSTANCE_CUSTOM.b) * fps * INSTANCE_CUSTOM.a), frames);
	int row = int(frame);
	int column = int(UV.x + 0.5) * 3;
	vec4 x_row = texelFetch(bones, ivec2(column, row), 0);
	vec4 y_row = texelFetch(bones, ivec2(column + 1, row), 0);
	vec4 z_row = texelFetch(bones, ivec2(column + 2, row), 0);
	vec4 point = vec4(VERTEX, 1.0);
	VERTEX = vec3(dot(x_row, point), dot(y_row, point), dot(z_row, point));
	NORMAL = normalize(vec3(dot(x_row.xyz, NORMAL), dot(y_row.xyz, NORMAL), dot(z_row.xyz, NORMAL)));
}

void fragment() {
	ALBEDO = COLOR.rgb;
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
	METALLIC = 0.0;
}
