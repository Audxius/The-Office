shader_type spatial;
render_mode unshaded, cull_disabled;

uniform sampler2D desktop_texture : source_color, hint_default_black, filter_linear, repeat_disable;
uniform bool show_desktop = false;

vec3 spreadsheet(vec2 uv) {
	if (uv.y < 0.13) {
		return vec3(0.10, 0.38, 0.28);
	}
	if (uv.y < 0.24 || uv.y > 0.92) {
		return vec3(0.63, 0.72, 0.70);
	}

	vec2 grid = vec2(uv.x, (uv.y - 0.24) / 0.68) * vec2(7.0, 7.0);
	vec2 cell = fract(grid);
	vec2 index = floor(grid);
	vec3 paper = mix(vec3(0.89, 0.93, 0.89), vec3(0.73, 0.83, 0.78), mod(index.y, 2.0));
	if (index.x == 0.0 || index.y == 0.0) {
		paper = vec3(0.51, 0.67, 0.59);
	}
	if (index.x == 3.0 && index.y == 2.0) {
		paper = vec3(0.50, 0.78, 0.66);
	}
	float grid_line = max(1.0 - smoothstep(0.02, 0.10, cell.x), 1.0 - smoothstep(0.02, 0.12, cell.y));
	float entry_width = 0.46 + 0.27 * fract(index.x * 0.618 + index.y * 0.37);
	float entry = step(0.22, cell.x) * step(cell.x, entry_width);
	entry *= step(0.43, cell.y) * step(cell.y, 0.59);
	paper = mix(paper, vec3(0.39, 0.53, 0.47), grid_line * 0.82);
	return mix(paper, vec3(0.27, 0.40, 0.35), entry * 0.75);
}

void fragment() {
	if (show_desktop) {
		ALBEDO = texture(desktop_texture, UV).rgb * 0.91 + vec3(0.012, 0.019, 0.032);
	} else {
		ALBEDO = spreadsheet(UV);
	}
}
