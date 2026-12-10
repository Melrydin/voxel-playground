shader_type spatial;
// Flat voxel colours come in linear space through the vertex colour, AO already baked in.

uniform float emission_energy = 0.0;

void fragment() {
	ALBEDO = COLOR.rgb;
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
	METALLIC = 0.0;
	EMISSION = COLOR.rgb * emission_energy;
}
