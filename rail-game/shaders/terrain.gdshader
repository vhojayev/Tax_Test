shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

uniform sampler2D height_map : filter_linear, repeat_disable;
uniform sampler2D satellite : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform sampler2D paint_map : filter_linear, repeat_disable;   // r: bare ground (streets, cuttings)
uniform sampler2D price_map : filter_linear, repeat_disable;
uniform sampler2D grass_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D grass_nrm : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rock_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D rock_nrm : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D snow_nrm : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D gravel_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float map_size = 4800.0;
uniform float map_n = 1025.0;
uniform float snow_line = 100.0;
uniform float overlay = 0.0;

varying vec3 world;

// The browser's renderer hands over picture colours still encoded and expects the result encoded too.
vec3 linear(vec3 c) {
	return OUTPUT_IS_SRGB ? pow(c, vec3(2.2)) : c;
}

vec2 to_uv(vec2 p) {
	return ((p / map_size + 0.5) * (map_n - 1.0) + 0.5) / map_n;
}

void vertex() {
	world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float h = textureLod(height_map, to_uv(world.xz), 0.0).r;
	VERTEX.y = h - UV2.x * 14.0;   // UV2.x marks the skirt that hides LOD seams
	world.y = h;
}

void fragment() {
	vec2 uv = to_uv(world.xz);
	float t = 1.0 / map_n;
	float cell = map_size / (map_n - 1.0);
	float hx = texture(height_map, uv - vec2(t, 0)).r - texture(height_map, uv + vec2(t, 0)).r;
	float hz = texture(height_map, uv - vec2(0, t)).r - texture(height_map, uv + vec2(0, t)).r;
	vec3 n = normalize(vec3(hx, 2.0 * cell, hz));
	float dist = length(world - CAMERA_POSITION_WORLD);
	float near = 1.0 - smoothstep(250.0, 1300.0, dist);

	vec3 sat = linear(texture(satellite, world.xz / map_size + 0.5).rgb);
	vec2 p = world.xz;
	// Two scales of the same texture, so that tiling does not show.
	vec3 g = linear(texture(grass_tex, p / 23.0).rgb) * 0.6 + linear(texture(grass_tex, p.yx / 91.0).rgb) * 0.4;
	vec3 r = linear(texture(rock_tex, p / 37.0).rgb) * 0.6 + linear(texture(rock_tex, p.yx / 131.0).rgb) * 0.4;
	float steep = smoothstep(0.86, 0.66, n.y + (r.g - 0.35) * 0.15);
	vec3 detail = mix(g / 0.16, r / 0.22, steep);
	float lum = dot(detail, vec3(0.333));
	vec3 col = sat * mix(1.0, clamp(lum, 0.35, 2.0), 0.85 * near + 0.15) * 1.1;

	float bare = texture(paint_map, uv).r;
	vec3 gravel = linear(texture(gravel_tex, p / 13.0).rgb) * vec3(0.74, 0.80, 0.84);
	col = mix(col, gravel, bare * 0.85);

	float snow = smoothstep(snow_line, snow_line + 26.0, world.y + (g.g - 0.15) * 90.0 + n.y * 10.0);
	snow *= smoothstep(0.62, 0.80, n.y) * (1.0 - bare);
	col = mix(col, vec3(0.86, 0.89, 0.94), snow);

	vec3 d = mix(texture(grass_nrm, p / 23.0).xyz, texture(rock_nrm, p / 37.0).xyz, steep) * 2.0 - 1.0;
	d = mix(d, texture(snow_nrm, p / 29.0).xyz * 2.0 - 1.0, snow);
	n = normalize(n + vec3(d.x, 0.0, -d.y) * near * mix(0.55, 0.9, steep));

	if (overlay > 0.0) {
		vec4 price = texture(price_map, world.xz / map_size + 0.5);
		col = mix(vec3(dot(col, vec3(0.333))), price.rgb, 0.62 * overlay);
	}
	ALBEDO = OUTPUT_IS_SRGB ? pow(max(col, 0.0), vec3(1.0 / 2.2)) : col;
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);
	ROUGHNESS = mix(0.95, 0.6, snow);
	SPECULAR = 0.2;
}
