shader_type spatial;
render_mode shadows_disabled;
// Emissive bits. mode 0: steady (vertex colour * energy, scaled by the per-instance
// `glow`, which light fixtures drive from their OmniLight). mode 1: blinking LEDs,
// phase taken from vertex alpha. mode 2: dying CRT - scanlines, roll bar, dropouts.

uniform int mode = 0;
uniform float energy = 2.0;
instance uniform float glow = 1.0;
instance uniform vec3 tint : source_color = vec3(1.0);

varying vec3 opos;

void vertex() {
	opos = VERTEX;
}

void fragment() {
	vec3 c = COLOR.rgb * tint;
	float k = glow;
	float phase = COLOR.a * 97.0;
	if (mode == 1) {
		float rate = 0.6 + fract(phase * 0.37) * 5.0;
		float s = sin(TIME * rate + phase);
		float busy = step(0.2, sin(TIME * 0.31 + phase * 3.0));
		k *= mix(step(0.0, s), 1.0, step(0.75, fract(phase * 0.71))) * mix(0.25, 1.0, busy);
	} else if (mode == 2) {
		float t = TIME + phase;
		float scan = 0.75 + 0.25 * sin(opos.y * 420.0);
		float roll = smoothstep(0.0, 0.08, abs(fract(opos.y * 1.3 - t * 0.21) - 0.5));
		float flick = 0.55 + 0.45 * sin(t * 47.0) * sin(t * 13.1);
		float dead = step(0.35, sin(t * 0.63) * sin(t * 1.7 + 1.0) + 0.55);
		k *= scan * mix(1.6, 1.0, roll) * mix(0.03, 1.0, dead) * (0.75 + 0.25 * flick);
	}
	ALBEDO = c * 0.25 * (0.15 + 0.85 * clamp(k, 0.0, 1.0));
	ROUGHNESS = 0.35;
	EMISSION = c * energy * k;
}
