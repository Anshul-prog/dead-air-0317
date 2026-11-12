shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_back, shadows_disabled;
// Thin overlay quads laid on the shell: mode 0 puddle (dark, mirror-smooth, ragged
// edge), mode 1 worn hazard stripes, mode 2 chain-link mesh (alpha), mode 3 glass.

uniform int mode = 0;
uniform sampler2D noise_tex : repeat_enable, filter_linear_mipmap;

varying vec3 wpos;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	if (mode == 0) {
		vec2 p = UV * 2.0 - 1.0;
		float n = texture(noise_tex, wpos.xz * 0.35).r;
		float d = length(p) + (n - 0.5) * 0.9;
		float a = 1.0 - smoothstep(0.55, 0.72, d);
		ALBEDO = vec3(0.01, 0.013, 0.015);
		ROUGHNESS = 0.03;
		SPECULAR = 0.9;
		ALPHA = a * 0.9;
	} else if (mode == 1) {
		float n = texture(noise_tex, wpos.xz * 0.9).r;
		float s = step(0.5, fract((wpos.x + wpos.z) * 2.2));
		vec3 c = mix(vec3(0.02), vec3(0.62, 0.47, 0.05), s);
		float wear = smoothstep(0.38, 0.62, n);
		ALBEDO = c * (0.5 + 0.6 * n);
		ROUGHNESS = 0.75;
		ALPHA = (1.0 - wear * 0.85) * 0.92 * COLOR.a;
	} else if (mode == 2) {
		vec2 p = UV * vec2(COLOR.r, COLOR.g) * 255.0;   // repeats packed in colour
		vec2 d = abs(fract(vec2(p.x + p.y, p.x - p.y)) - 0.5);
		float wire = 1.0 - smoothstep(0.03, 0.09, min(d.x, d.y));
		float px = fwidth(p.x);
		wire = mix(wire, 0.22, smoothstep(0.15, 0.5, px));
		ALBEDO = vec3(0.16, 0.17, 0.18);
		METALLIC = 0.7;
		ROUGHNESS = 0.5;
		ALPHA = wire;
	} else {
		float n = texture(noise_tex, UV * 1.5).r;
		float f = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.0);
		ALBEDO = mix(vec3(0.05, 0.09, 0.09), vec3(0.2, 0.24, 0.24), smoothstep(0.5, 0.8, n));
		ROUGHNESS = 0.06 + 0.4 * smoothstep(0.45, 0.8, n);
		SPECULAR = 0.8;
		ALPHA = clamp(0.22 + f * 0.6 + smoothstep(0.5, 0.8, n) * 0.35, 0.0, 1.0);
	}
}
