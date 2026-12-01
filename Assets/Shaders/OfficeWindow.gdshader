shader_type spatial;
render_mode unshaded, cull_disabled;

float hash(float value) {
	return fract(sin(value * 127.1) * 43758.5453);
}

void fragment() {
	vec2 uv = UV;
	float block = floor(uv.x * 12.0);
	float building_height = 0.21 + 0.38 * hash(block + 9.0);
	float silhouette = step(building_height, uv.y) * step(0.13, fract(uv.x * 12.0));
	vec2 cells = uv * vec2(50.0, 19.0);
	vec2 cell_uv = fract(cells);
	float window_shape = step(0.18, cell_uv.x) * step(cell_uv.x, 0.72);
	window_shape *= step(0.23, cell_uv.y) * step(cell_uv.y, 0.74);
	float lamp = step(0.67, hash(floor(cells.x) + 77.0 * floor(cells.y)));
	vec3 sky = mix(vec3(0.025, 0.105, 0.150), vec3(0.09, 0.21, 0.26), uv.y);
	vec3 city = mix(vec3(0.013, 0.033, 0.045), vec3(0.65, 0.70, 0.43), lamp * window_shape * 0.72);
	vec2 rain_uv = vec2(uv.x + uv.y * 0.09, uv.y) * vec2(122.0, 7.0);
	float column = floor(rain_uv.x);
	float rain_y = fract(rain_uv.y - TIME * (0.7 + 1.25 * hash(column)) + hash(column + 17.0));
	float rain = step(0.90, fract(rain_uv.x)) * smoothstep(0.58, 0.97, rain_y);
	ALBEDO = mix(sky, city, silhouette) + vec3(0.12, 0.38, 0.51) * rain * 0.37;
}
