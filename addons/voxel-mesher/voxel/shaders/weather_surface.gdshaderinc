global uniform float wind_strength;
global uniform float weather_wind_offset;
global uniform float wetness;
global uniform float cloud_cover;
global uniform sampler2D cloud_noise : filter_linear, repeat_enable;

float surface_wetness(vec3 surface_normal) {
	return surface_normal.y > 0.7 ? wetness : 0.0;
}

vec3 weather_color(vec3 color, vec3 surface_position, float wet_surface) {
	if (cloud_cover > 0.0) {
		vec2 drift = vec2(0.8, 0.6) * (TIME + 3.0 * weather_wind_offset) * 0.01;
		float shade = texture(cloud_noise, surface_position.xz / 80.0 + drift).r;
		color *= 1.0 - 0.35 * cloud_cover * shade;
	}
	return color * (1.0 - 0.25 * wet_surface);
}
