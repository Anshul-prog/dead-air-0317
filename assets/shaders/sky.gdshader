shader_type spatial;
render_mode unshaded, cull_front, fog_disabled, shadows_disabled, depth_draw_never;
// Night sky dome over the yard: overcast, a smothered moon, slow cloud drift.

uniform sampler2D noise_tex : repeat_enable, filter_linear_mipmap;
uniform vec3 moon_dir = vec3(0.4, 0.5, -0.76);
uniform float brightness = 1.0;

varying vec3 dir;

void vertex() {
	dir = normalize(VERTEX);
}

void fragment() {
	vec3 d = normalize(dir);
	vec2 uv = d.xz / (abs(d.y) + 0.35);
	float c1 = texture(noise_tex, uv * 0.22 + TIME * vec2(0.004, 0.0015)).r;
	float c2 = texture(noise_tex, uv * 0.6 - TIME * vec2(0.002, 0.004)).r;
	float cloud = smoothstep(0.3, 0.8, c1 * 0.65 + c2 * 0.35);
	float moon = max(dot(d, normalize(moon_dir)), 0.0);
	vec3 base = mix(vec3(0.012, 0.018, 0.028), vec3(0.03, 0.045, 0.06), cloud);
	base += vec3(0.16, 0.2, 0.25) * pow(moon, 14.0) * (0.35 + 0.65 * cloud);
	base += vec3(0.5, 0.56, 0.6) * pow(moon, 900.0) * (1.0 - cloud * 0.8);
	float horizon = 1.0 - smoothstep(-0.05, 0.3, d.y);
	base = mix(base, vec3(0.02, 0.03, 0.04), horizon);
	ALBEDO = base * brightness;
}
