shader_type spatial;
render_mode diffuse_toon, specular_toon;

uniform vec4 base_color : source_color = vec4(0.48, 0.50, 0.46, 1.0);
uniform float grout = 0.18;

varying vec2 office_position;

void vertex() {
	office_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
}

void fragment() {
	// Integer X/Z positions are tile centers, including across department boundaries.
	vec2 grid = office_position + vec2(0.5);
	vec2 tile = floor(grid);
	vec2 local = fract(grid);
	float checker = mod(tile.x + tile.y, 2.0);
	vec2 boundary = min(local, 1.0 - local);
	vec2 pixel_width = max(fwidth(office_position), vec2(0.004));
	vec2 seams = 1.0 - smoothstep(vec2(0.013), vec2(0.013) + pixel_width, boundary);
	float seam = max(seams.x, seams.y);
	ALBEDO = base_color.rgb * (0.955 + checker * 0.09 - seam * grout);
	ROUGHNESS = 0.94;
}
