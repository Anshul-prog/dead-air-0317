shader_type spatial;
// Generic prop surface for batched set dressing. Albedo comes from the vertex colour so
// one material covers hundreds of differently painted boxes. A cheap object-space
// noise projection adds grime; `rust` blends an oxide colour into the noise peaks.

uniform float rough = 0.7;
uniform float metal = 0.0;
uniform float grime = 0.5;
uniform float rust = 0.0;
uniform float emission_k = 0.0;
uniform sampler2D noise_tex : repeat_enable, filter_linear_mipmap;

varying vec3 opos;
varying vec3 onrm;

void vertex() {
	opos = VERTEX;
	onrm = NORMAL;
}

void fragment() {
	vec3 an = abs(onrm);
	vec2 uv = an.y > 0.5 ? opos.xz : (an.x > 0.5 ? opos.zy : opos.xy);
	float n = texture(noise_tex, uv * 0.7).r;
	float n2 = texture(noise_tex, uv * 0.13 + vec2(0.37, 0.11)).r;
	vec3 col = COLOR.rgb * (1.0 - grime * 0.55 + grime * 0.75 * n);
	float rs = smoothstep(0.62 - rust * 0.3, 0.8 - rust * 0.25, n2 * 0.6 + n * 0.4) * step(0.001, rust);
	col = mix(col, vec3(0.24, 0.115, 0.055) * (0.5 + n), rs);
	// Dirt settles on upward faces and near the ground.
	float settle = clamp(onrm.y, 0.0, 1.0) * 0.18 + (1.0 - smoothstep(0.0, 0.25, opos.y)) * 0.25;
	col *= 1.0 - settle * grime;
	ALBEDO = col;
	ROUGHNESS = clamp(mix(rough + (n - 0.5) * 0.3, 0.95, rs), 0.05, 1.0);
	METALLIC = metal * (1.0 - rs);
	EMISSION = COLOR.rgb * emission_k;
}
