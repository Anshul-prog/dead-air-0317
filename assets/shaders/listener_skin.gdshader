shader_type spatial;
// The Listener's skin: pale, damp, slightly translucent, with dark veins under the
// surface and a cold fresnel rim so the silhouette survives at the edge of a torch.

uniform vec3 skin_color : source_color = vec3(0.6, 0.6, 0.57);
uniform vec3 vein_color : source_color = vec3(0.17, 0.2, 0.26);
uniform vec3 rim_color : source_color = vec3(0.4, 0.55, 0.62);
uniform float rim_power = 2.6;
uniform float rim_energy = 0.22;
uniform float dark = 0.0;          // 1 = orifice / pit material
uniform sampler2D noise_tex : repeat_enable, filter_linear_mipmap;
uniform sampler2D vein_tex : repeat_enable, filter_linear_mipmap;

varying vec3 opos;
varying vec3 onrm;

void vertex() {
	opos = VERTEX;
	onrm = NORMAL;
	// Slow uneven breathing swell.
	VERTEX += NORMAL * sin(TIME * 1.3 + VERTEX.y * 5.0) * 0.0025;
}

void fragment() {
	vec3 an = abs(normalize(onrm));
	an = an * an;
	an /= (an.x + an.y + an.z);
	vec2 sc = vec2(2.2, 1.1);
	float n = texture(noise_tex, opos.zy * sc).r * an.x + texture(noise_tex, opos.xz * sc).r * an.y + texture(noise_tex, opos.xy * sc).r * an.z;
	float v = texture(vein_tex, opos.zy * 1.6).r * an.x + texture(vein_tex, opos.xz * 1.6).r * an.y + texture(vein_tex, opos.xy * 1.6).r * an.z;
	float vein = 1.0 - smoothstep(0.0, 0.14, abs(v - 0.5));
	vec3 col = skin_color * (0.72 + 0.5 * n);
	col = mix(col, col * vec3(0.8, 0.72, 0.7), smoothstep(0.55, 0.8, n));   // bruised mottling
	col = mix(col, vein_color, vein * 0.5 * smoothstep(0.3, 0.6, n));
	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), rim_power);
	if (dark > 0.5) {
		ALBEDO = vec3(0.012, 0.008, 0.008);
		ROUGHNESS = 0.35;
		SPECULAR = 0.6;
	} else {
		ALBEDO = col;
		ROUGHNESS = clamp(0.28 + 0.3 * n - vein * 0.1, 0.1, 1.0);
		SPECULAR = 0.7;
		SSS_STRENGTH = 0.35;
		BACKLIGHT = vec3(0.16, 0.07, 0.06);
		RIM = 0.6;
		RIM_TINT = 0.4;
		EMISSION = rim_color * fres * rim_energy;
	}
}
