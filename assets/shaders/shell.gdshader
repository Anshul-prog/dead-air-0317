shader_type spatial;
render_mode cull_disabled, diffuse_burley;
// Procedural world-space triplanar surfaces for the facility shell.
// kind: 0 stained concrete, 1 painted wall, 2 metal plate, 3 grating, 4 gravel, 5 rubber, 6 ceiling tile

uniform int kind = 0;
uniform vec3 base_color : source_color = vec3(0.3);
uniform vec3 low_color : source_color = vec3(0.1);
uniform vec3 stripe_color : source_color = vec3(0.6, 0.1, 0.08);
uniform float stripe_amount = 0.0;
uniform float band_height = 1.1;
uniform float grime_amount = 1.0;
uniform float seed = 0.0;

varying vec3 wpos;
varying vec3 wnor;

float h21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(h21(i), h21(i + vec2(1.0, 0.0)), f.x), mix(h21(i + vec2(0.0, 1.0)), h21(i + vec2(1.0, 1.0)), f.x), f.y);
}

float fbm(vec2 p) {
	float a = 0.5;
	float s = 0.0;
	for (int i = 0; i < 4; i++) {
		s += a * vnoise(p);
		p = p * 2.03 + 17.1;
		a *= 0.5;
	}
	return s;
}

float seam(float v, float w) {
	float f = fract(v);
	return 1.0 - smoothstep(0.0, w, min(f, 1.0 - f));
}

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnor = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec3 n = abs(wnor);
	vec2 uv;
	if (n.y > 0.6) {
		uv = wpos.xz;
	} else if (n.x > n.z) {
		uv = vec2(wpos.z, wpos.y);
	} else {
		uv = vec2(wpos.x, wpos.y);
	}
	uv += vec2(seed * 7.1, seed * 3.3);
	float y = wpos.y;
	float big = fbm(uv * 0.35);
	float mid = fbm(uv * 1.7 + 5.0);
	float fine = vnoise(uv * 16.0);
	vec3 col = base_color;
	float rough = 0.85;
	float metal = 0.0;

	if (kind == 1) {
		// Painted wall: dark lower band, trim line, optional stripe, panel seams, grime.
		float band = smoothstep(band_height + 0.03, band_height - 0.03, y);
		col = mix(base_color * (0.85 + 0.3 * big), low_color * (0.8 + 0.4 * mid), band);
		float trim = step(band_height, y) * step(y, band_height + 0.07);
		col *= 1.0 - 0.5 * trim;
		float st = step(band_height + 0.14, y) * step(y, band_height + 0.22);
		col = mix(col, stripe_color, st * stripe_amount);
		col *= 1.0 - 0.35 * seam(uv.x * 0.5, 0.012) * 0.8;
		float dirt = smoothstep(1.8, 0.0, y) * (0.35 + 0.65 * mid);
		float streak = smoothstep(0.55, 0.92, vnoise(vec2(uv.x * 9.0, uv.y * 0.55 + big * 3.0))) * smoothstep(3.2, 0.4, y);
		float ceil_dirt = smoothstep(2.3, 3.6, y) * (0.2 + 0.5 * mid);
		col *= 1.0 - (dirt * 0.55 + streak * 0.3 + ceil_dirt * 0.4) * grime_amount;
		// Chipped paint exposes grey concrete low on the wall.
		float chip = step(0.965, fine) * step(0.5, mid) * smoothstep(1.4, 0.2, y);
		col = mix(col, vec3(0.15, 0.16, 0.16) * (0.6 + 0.5 * fine), chip * 0.7);
		rough = 0.78 + 0.2 * mid - 0.3 * streak;
	} else if (kind == 2) {
		// Metal plate: 1 x 1 m plates, seams, rivets, scratches, rust bleed.
		vec2 pc = uv;
		float s = max(seam(pc.x, 0.02), seam(pc.y, 0.02));
		vec2 cell = fract(pc) - 0.5;
		float rivet = 1.0 - smoothstep(0.018, 0.03, length(abs(cell) - vec2(0.44)));
		float scr = smoothstep(0.7, 1.0, vnoise(vec2(uv.x * 55.0, uv.y * 2.5)));
		col = base_color * (0.8 + 0.4 * big);
		col *= 1.0 - 0.55 * s;
		col += vec3(0.07) * rivet;
		col += vec3(0.05) * scr;
		float rust = smoothstep(0.58, 0.8, mid) * smoothstep(1.5, 0.0, y);
		col = mix(col, vec3(0.22, 0.12, 0.07), rust * 0.5 * grime_amount);
		float dirt = smoothstep(0.55, 0.9, fbm(uv * 0.9 + 9.0));
		col *= 1.0 - dirt * 0.4 * grime_amount;
		metal = 0.5 * (1.0 - dirt * 0.6);
		rough = 0.42 + 0.35 * dirt + 0.15 * (1.0 - scr);
	} else if (kind == 3) {
		// Walkway grating: bars and dark holes, bold frames every metre.
		vec2 g = fract(uv / 0.16);
		float bar = step(g.x, 0.24) + step(g.y, 0.24);
		bar = clamp(bar, 0.0, 1.0);
		float frame = max(seam(uv.x, 0.03), seam(uv.y, 0.03));
		float solid = clamp(bar + frame, 0.0, 1.0);
		col = mix(base_color * 0.06, base_color * (1.2 + 0.4 * big), solid);
		col *= 1.0 - 0.3 * smoothstep(0.55, 0.8, mid) * grime_amount;
		metal = 0.45 * solid;
		rough = 0.5;
	} else if (kind == 4) {
		float peb = vnoise(uv * 38.0) * 0.5 + vnoise(uv * 11.0) * 0.5;
		col = base_color * (0.55 + 0.9 * peb) * (0.8 + 0.4 * big);
		float wet = smoothstep(0.55, 0.72, fbm(uv * 0.7 + 3.0));
		col *= 1.0 - 0.45 * wet;
		rough = 1.0 - 0.7 * wet;
	} else if (kind == 5) {
		// Rubber flooring: moulded diagonal ribs, worn tracks.
		float rib = 0.5 + 0.5 * sin((uv.x + uv.y) * 38.0);
		col = base_color * (0.8 + 0.25 * rib) * (0.85 + 0.3 * big);
		col *= 1.0 - 0.5 * seam(uv.x, 0.015) * 0.7 - 0.5 * seam(uv.y, 0.015) * 0.7;
		float wear = smoothstep(0.5, 0.8, mid);
		col = mix(col, col * 1.5, wear * 0.3);
		rough = 0.9 - 0.3 * wear;
	} else if (kind == 6) {
		// Ceiling tiles on a 0.6 m grid with water stains.
		vec2 t = uv / 0.6;
		float s = max(seam(t.x, 0.03), seam(t.y, 0.03));
		float stain = smoothstep(0.55, 0.8, fbm(uv * 0.5 + 7.0));
		col = base_color * (0.8 + 0.3 * mid);
		col *= 1.0 - 0.5 * s;
		col = mix(col, col * vec3(0.7, 0.62, 0.45), stain * 0.7 * grime_amount);
		rough = 0.95;
	} else {
		// Stained concrete: slab joints, cracks, damp patches.
		col = base_color * (0.75 + 0.5 * big) * (0.92 + 0.16 * fine);
		float s = max(seam(uv.x * 0.5, 0.01), seam(uv.y * 0.5, 0.01));
		col *= 1.0 - 0.5 * s;
		float c = abs(fbm(uv * 1.1 + 2.0) - 0.5);
		float crack = 1.0 - smoothstep(0.0, 0.012, c);
		col *= 1.0 - 0.6 * crack;
		float stain = smoothstep(0.52, 0.75, fbm(uv * 0.6 + 4.0));
		col = mix(col, col * vec3(0.55, 0.6, 0.62), stain * grime_amount);
		rough = 0.92 - 0.45 * stain;
	}
	ALBEDO = col;
	ROUGHNESS = clamp(rough, 0.05, 1.0);
	METALLIC = metal;
	SPECULAR = 0.4;
}
