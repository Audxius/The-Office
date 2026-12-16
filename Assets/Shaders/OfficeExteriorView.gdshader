shader_type spatial;
render_mode unshaded, cull_disabled;

float hash(float n) {
	return fract(sin(n * 127.1) * 43758.5453);
}

void fragment() {
	vec2 uv = UV;
	float far_id = floor(uv.x * 14.0);
	float far_top = 0.24 + 0.40 * hash(far_id + 4.0);
	float far_city = step(far_top, uv.y) * step(0.035, fract(uv.x * 14.0));
	float near_id = floor(uv.x * 8.0);
	float near_top = 0.30 + 0.38 * hash(near_id + 31.0);
	float near_city = step(near_top, uv.y) * step(0.04, fract(uv.x * 8.0));
	vec3 sky = mix(vec3(0.025, 0.07, 0.13), vec3(0.16, 0.31, 0.43), uv.y);
	vec3 city = mix(sky, vec3(0.055, 0.12, 0.19), far_city * 0.78);
	city = mix(city, vec3(0.026, 0.055, 0.09), near_city * 0.9);

	vec2 cells = uv * vec2(42.0, 15.0);
	vec2 local = fract(cells);
	vec2 cell_id = floor(cells);
	float window_shape = step(0.22, local.x) * step(local.x, 0.72);
	window_shape *= step(0.16, local.y) * step(local.y, 0.76);
	float building = max(far_city, near_city);
	float lit = step(0.78, hash(cell_id.x + cell_id.y * 19.0 + 7.0));
	float lights = window_shape * lit * building;
	city = mix(city, vec3(0.91, 0.65, 0.34), lights * 0.84);
	ALBEDO = city;
}
