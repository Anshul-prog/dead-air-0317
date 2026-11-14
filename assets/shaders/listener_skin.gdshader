shader_type spatial;
render_mode cull_back;
// The Listener's skin: pale desaturated grey, damp (never glossy), mottled and veined
// from two lookups of one 3D noise, a warm back-scatter in thin parts (fingers, ears)
// and a cold fresnel rim + a whisper of self-light so the silhouette survives at the
// edge of a torch and against red emergency light.

uniform vec3 skin_color : source_color = vec3(0.285, 0.295, 0.28);
uniform vec3 shade_color : source_color = vec3(0.14, 0.15, 0.155);
uniform vec3 green_color : source_color = vec3(0.17, 0.22, 0.18);
uniform vec3 vein_color : source_color = vec3(0.22, 0.25, 0.34);
uniform vec3 bruise_color : source_color = vec3(0.27, 0.24, 0.25);
uniform vec3 warm_color : source_color = vec3(0.5, 0.2, 0.14);
uniform vec3 rim_color : source_color = vec3(0.42, 0.58, 0.68);
uniform float rim_power = 2.4;
uniform float rim_energy = 0.26;
uniform float self_light = 0.04;
uniform float thin = 0.0;           // 1 = thin flesh (fingers, ears): warm translucent falloff
uniform float dark = 0.0;           // 1 = orifice / pit material
uniform float ribs = 0.0;          // chest: shallow rib ridges under the skin
uniform float eye_dent = 0.0;      // face: smooth shallow depressions where eyes would be
uniform float tint = 1.0;          // darker material for joints
uniform float noise_scale = 2.2;
uniform sampler3D noise_tex : repeat_enable, filter_linear_mipmap;

varying vec3 opos;
varying float dent;
varying float ridge;

float rib_ridge(vec3 p) {
	float r = pow(0.5 + 0.5 * sin(p.y * 6.2832 / 0.052), 2.0);
	return r * smoothstep(-0.015, 0.035, p.z) * ribs;
}
float eye_depr(vec3 p) {
	vec2 q = vec2((abs(p.x) - 0.027) / 0.027, (p.y - 0.2) / 0.036);
	return (1.0 - smoothstep(0.55, 1.0, length(q))) * smoothstep(0.0, 0.03, p.z) * eye_dent;
}

void vertex() {
	opos = VERTEX;
	// Slow uneven breathing swell.
	dent = eye_depr(opos);
	ridge = rib_ridge(opos);
	VERTEX += NORMAL * (sin(TIME * 1.3 + VERTEX.y * 5.0) * 0.0015 + ridge * 0.006 - dent * 0.007);
}

void fragment() {
	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), rim_power);
	if (dark > 0.5) {
		ALBEDO = vec3(0.010, 0.006, 0.007);
		ROUGHNESS = 0.7;
		SPECULAR = 0.2;
		EMISSION = rim_color * fres * 0.03;
	} else {
		float n = texture(noise_tex, opos * noise_scale).r;                 // blotches
		float d = texture(noise_tex, opos * noise_scale * 3.1 + vec3(7.3)).r; // fine damage / veins
		vec3 col = mix(shade_color, skin_color, smoothstep(0.15, 0.85, n));
		float vein = 1.0 - smoothstep(0.0, 0.045, abs(d - 0.5));            // thin ridged lines
		col = mix(col, vein_color, vein * 0.4 * smoothstep(0.3, 0.55, n));
		col = mix(col, bruise_color, smoothstep(0.66, 0.85, d) * 0.45);       // damaged patches
		col = mix(col, green_color, smoothstep(0.35, 0.75, d) * 0.5);        // cold grey-green mottling
		col *= 0.9 + 0.2 * d;
		col *= tint;
		col *= 1.0 - 0.45 * (1.0 - ridge) * step(0.5, ribs) * smoothstep(-0.015, 0.035, opos.z); // dark between ribs
		col *= 1.0 - 0.45 * dent;
		NORMAL = normalize(NORMAL + 0.5 * (ridge - 0.5) * ribs * normalize((VIEW_MATRIX * MODEL_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz));
		float wet = smoothstep(0.55, 0.8, n);
		ALBEDO = col;
		ROUGHNESS = mix(0.78, 0.5, wet);
		SPECULAR = 0.2 + 0.2 * wet;
		SSS_STRENGTH = 0.0;
		// Thin parts glow warm where light passes through the flesh.
		BACKLIGHT = warm_color * (0.08 + 0.5 * thin);
		RIM = 0.35;
		RIM_TINT = 0.5;
		EMISSION = rim_color * fres * rim_energy + col * self_light + warm_color * thin * (0.015 + 0.04 * fres);
	}
}
