shader_type spatial;
// Brick or clapboard walls with windows, sized in real units whatever the box is scaled to.
uniform sampler2D wall_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D roof_tex : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float clapboard = 0.0;
uniform float windows = 1.0;
varying vec3 size_pos;
varying vec3 size;
varying vec3 obj_n;

void vertex() {
	size = vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz), length(MODEL_MATRIX[2].xyz));
	size_pos = VERTEX * size;
	obj_n = NORMAL;
}

void fragment() {
	bool side_x = abs(obj_n.x) > 0.5;
	vec2 uv = side_x ? size_pos.zy : size_pos.xy;
	float width = side_x ? size.z : size.x;
	vec3 col;
	float rough = 0.9;
	if (obj_n.y > 0.3) {
		col = texture(roof_tex, size_pos.xz / 5.0).rgb * mix(vec3(0.8), COLOR.rgb, 0.35);
	} else {
		if (clapboard > 0.5) {
			float b = fract(uv.y / 0.32);
			col = COLOR.rgb * mix(0.62, 1.0, smoothstep(0.0, 0.18, b)) * (0.9 + 0.1 * texture(wall_tex, uv / 7.0).g);
		} else {
			col = texture(wall_tex, uv / 3.5).rgb * COLOR.rgb * 1.5;
		}
		// Window grid with sills and frames.
		vec2 pitch = vec2(width / max(1.0, floor(width / 2.6)), 3.2);
		vec2 c = vec2(fract((uv.x + width * 0.5) / pitch.x) * pitch.x - pitch.x * 0.5, mod(uv.y, pitch.y) - 1.75);
		vec2 half_size = vec2(0.52, 0.85);
		bool wall_ok = uv.y > 0.3 && uv.y < size.y - 0.9 && windows > 0.5;
		vec2 q = abs(c) - half_size;
		if (wall_ok && max(q.x, q.y) < 0.14) {
			col = vec3(0.62, 0.58, 0.50);
			if (max(q.x, q.y) < 0.0 && abs(c.x) > 0.04 && abs(c.y) > 0.04) {
				col = vec3(0.035, 0.045, 0.055);
				rough = 0.12;
			}
		}
		col *= mix(0.55, 1.0, smoothstep(-0.5, 2.0, uv.y));   // grime near the ground
	}
	ALBEDO = col;
	ROUGHNESS = rough;
}
