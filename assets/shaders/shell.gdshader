shader_type spatial;
render_mode cull_disabled;
// Facility shell surface (floors / walls / ceilings). The shell mesh has no UVs, so
// everything is projected from world space along the dominant axis of the face normal
// (the shell is axis-aligned, so one projection per pixel is enough - 3 texture reads).
// kind: 0 concrete, 1 painted wall, 2 metal plate, 3 grating, 4 gravel, 5 lino tiles,
//       6 ceiling panels.

uniform int kind = 0;
uniform vec3 base_color : source_color = vec3(0.3);
uniform vec3 second_color : source_color = vec3(0.2);
uniform float dado_height = 1.15;
uniform float rough = 0.85;
uniform float metal = 0.0;
uniform float bump = 1.0;
uniform float wetness = 0.0;
uniform sampler2D noise_tex : repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D detail_tex : repeat_enable, filter_linear_mipmap_anisotropic;
uniform sampler2D normal_tex : repeat_enable, filter_linear_mipmap_anisotropic;

varying vec3 wpos;
varying vec3 wnrm;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = normalize(mat3(MODEL_MATRIX) * NORMAL);
}

float hash21(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

// 1 inside a groove centred on multiples of `period`, anti-aliased by pixel footprint.
float groove(float x, float period, float width) {
	float f = abs(fract(x / period + 0.5) - 0.5) * period;
	float w = max(width, fwidth(x) * 0.75);
	return (1.0 - smoothstep(w * 0.5, w, f)) * clamp(width / w, 0.0, 1.0);
}

void fragment() {
	vec3 n = normalize(wnrm);
	if (!FRONT_FACING) {
		n = -n;
	}
	vec3 an = abs(n);
	vec2 uv;
	vec3 tx;
	vec3 bx;
	bool horizontal = an.y > 0.5;
	if (horizontal) {
		uv = wpos.xz; tx = vec3(1.0, 0.0, 0.0); bx = vec3(0.0, 0.0, 1.0);
	} else if (an.x > 0.5) {
		uv = wpos.zy; tx = vec3(0.0, 0.0, 1.0); bx = vec3(0.0, 1.0, 0.0);
	} else {
		uv = wpos.xy; tx = vec3(1.0, 0.0, 0.0); bx = vec3(0.0, 1.0, 0.0);
	}
	float y = wpos.y;
	float n_lo = texture(noise_tex, uv * 0.11).r;          // broad stains
	float n_hi = texture(detail_tex, uv * 0.9).r;          // grain
	vec3 nm = texture(normal_tex, uv * 0.6).xyz * 2.0 - 1.0;
	float bump_k = bump;
	vec3 col = base_color;
	float r = rough;
	float m = metal;
	float ao = 1.0;

	if (kind == 0) {
		// Poured concrete: mottling, damp stains, formwork lines (walls) / joints (floor).
		col *= 0.72 + 0.5 * n_hi;
		float stain = smoothstep(0.52, 0.78, n_lo);
		col = mix(col, col * vec3(0.5, 0.52, 0.5), stain * 0.75);
		float g;
		if (horizontal) {
			g = max(groove(uv.x, 4.0, 0.035), groove(uv.y, 4.0, 0.035));
		} else {
			g = max(groove(y - 0.1, 1.25, 0.02), groove(uv.x, 2.0, 0.014) * 0.7);
			vec2 tie = vec2(fract(uv.x / 1.0 + 0.5) - 0.5, fract((y - 0.72) / 1.25 + 0.5) - 0.5) * vec2(1.0, 1.25);
			g = max(g, 1.0 - smoothstep(0.025, 0.04, length(tie)));
		}
		col *= 1.0 - g * 0.6;
		ao -= g * 0.3;
		r = mix(r, 0.45, stain * 0.5 + wetness * 0.5);
	} else if (kind == 1) {
		// Old two-tone paint: darker oil-paint dado, a stripe, flaking patches.
		float edge = dado_height + (texture(detail_tex, vec2(uv.x * 0.2, 0.3)).r - 0.5) * 0.012;
		float lower = 1.0 - smoothstep(edge - 0.004, edge + 0.004, y);
		col = mix(base_color, second_color, lower);
		float stripe = smoothstep(edge, edge + 0.006, y) * (1.0 - smoothstep(edge + 0.05, edge + 0.056, y));
		col = mix(col, second_color * 0.55, stripe);
		col *= 0.8 + 0.34 * n_hi;
		float flake_n = texture(noise_tex, uv * 0.37 + vec2(0.31, 0.77)).r * 0.65 + n_hi * 0.35;
		float low_bias = 1.0 - smoothstep(0.0, 1.6, y);
		float flake = smoothstep(0.66 - low_bias * 0.1, 0.7 - low_bias * 0.1, flake_n);
		vec3 plaster = vec3(0.33, 0.32, 0.3) * (0.7 + 0.5 * n_hi);
		col = mix(col, plaster, flake);
		r = mix(mix(0.72, 0.42, lower), 0.95, flake);
		bump_k *= mix(0.45, 1.3, flake);
		float skirt = 1.0 - smoothstep(0.1, 0.105, y);
		col = mix(col, vec3(0.035, 0.04, 0.04), skirt);
		r = mix(r, 0.5, skirt);
	} else if (kind == 2) {
		// Steel plate: 1 m panels, rivets, brushed scuffs, rust blooming from the seams.
		vec2 p = uv;
		float g = max(groove(p.x, 1.0, 0.012), groove(p.y, horizontal ? 1.0 : 1.2, 0.012));
		vec2 cellp = (fract(p / vec2(1.0, horizontal ? 1.0 : 1.2) + 0.5) - 0.5);
		vec2 rv = abs(cellp) - vec2(0.44);
		float rivet = 1.0 - smoothstep(0.012, 0.02, length(rv * vec2(1.0, horizontal ? 1.0 : 1.2)));
		float scuff = texture(detail_tex, uv * vec2(0.15, 2.4)).r;
		col *= 0.7 + 0.45 * scuff;
		float tile_h = hash21(floor(p / vec2(1.0, horizontal ? 1.0 : 1.2) + 0.5));
		col *= 0.88 + 0.2 * tile_h;
		float rust = smoothstep(0.55, 0.75, n_lo * 0.7 + n_hi * 0.3 + g * 0.2 + wetness * 0.08);
		col = mix(col, vec3(0.23, 0.11, 0.055) * (0.6 + 0.8 * n_hi), rust * 0.85);
		m = mix(m, 0.1, rust);
		r = mix(r - 0.15 * scuff, 0.95, rust);
		col *= 1.0 - g * 0.7;
		col += rivet * 0.05;
		ao -= g * 0.35;
		bump_k *= 0.5 + rust;
	} else if (kind == 3) {
		// Walkway grating: bearing bars over a black void, with a frame every metre.
		float px = max(fwidth(uv.x), fwidth(uv.y));
		float bars = max(groove(uv.x, 0.1, 0.022), groove(uv.y, 0.05, 0.008));
		float frame = max(groove(uv.x, 1.0, 0.05), groove(uv.y, 2.0, 0.05));
		float fade = smoothstep(0.02, 0.07, px);
		float mask = max(mix(bars, 0.42, fade), frame);
		vec3 steel = base_color * (0.7 + 0.5 * n_hi);
		float rust = smoothstep(0.5, 0.75, n_lo);
		steel = mix(steel, vec3(0.2, 0.1, 0.05), rust * 0.6);
		col = mix(vec3(0.004, 0.005, 0.006), steel, mask);
		m = mix(0.0, metal * (1.0 - rust * 0.7), mask);
		r = mix(1.0, rough, mask);
		ao = mix(0.25, 1.0, mask);
		bump_k *= mask;
	} else if (kind == 4) {
		// Wet gravel with standing water in the hollows.
		float g1 = texture(detail_tex, uv * 2.3).r;
		float g2 = texture(detail_tex, uv * 5.1 + vec2(0.4, 0.1)).r;
		col *= 0.45 + 0.9 * g1 * (0.6 + 0.6 * g2);
		col = mix(col, col * vec3(1.15, 1.0, 0.82), smoothstep(0.4, 0.7, n_lo) * 0.5);
		float pool = smoothstep(0.6, 0.68, texture(noise_tex, uv * 0.19 + vec2(0.13, 0.57)).r);
		col = mix(col, vec3(0.012, 0.015, 0.018), pool * 0.92);
		r = mix(0.82 - wetness * 0.3, 0.04, pool);
		nm = texture(normal_tex, uv * 2.6).xyz * 2.0 - 1.0;
		bump_k *= mix(2.2, 0.03, pool);
	} else if (kind == 5) {
		// Lino / rubber tiles, 0.5 m, faint checker, scuffed traffic lanes, a few dead tiles.
		vec2 t = floor(uv / 0.5);
		float th = hash21(t);
		float check = mod(t.x + t.y, 2.0);
		col = mix(base_color, second_color, check * 0.55);
		col *= 0.85 + 0.2 * th;
		col = mix(col, vec3(0.2, 0.19, 0.17), step(0.94, th) * 0.8);
		col *= 0.75 + 0.4 * n_hi;
		float dirt = smoothstep(0.45, 0.8, n_lo);
		col = mix(col, col * vec3(0.55, 0.5, 0.42), dirt * 0.7);
		float g = max(groove(uv.x, 0.5, 0.006), groove(uv.y, 0.5, 0.006));
		col *= 1.0 - g * 0.65;
		r = mix(rough - 0.25 * (1.0 - dirt), 0.95, max(g, step(0.94, th)));
		bump_k *= 0.25;
	} else {
		// Ceiling: suspended panel grid with water stains and the odd missing tile.
		vec2 t = floor(uv / vec2(1.0, 1.0));
		float th = hash21(t + 7.3);
		float g = max(groove(uv.x, 1.0, 0.03), groove(uv.y, 1.0, 0.03));
		col *= 0.8 + 0.3 * n_hi;
		col *= 0.9 + 0.15 * th;
		float stain = smoothstep(0.55, 0.72, n_lo);
		col = mix(col, col * vec3(0.5, 0.4, 0.28), stain * 0.8);
		float missing = step(0.93, th) * (1.0 - g);
		col = mix(col, vec3(0.006), missing);
		col = mix(col, second_color, g * 0.8);
		r = mix(rough, 0.6, g);
		m = g * 0.4;
		ao -= missing * 0.6;
		bump_k *= 0.6 * (1.0 - g);
	}

	if (!horizontal) {
		// Common wall weathering: damp rising from the floor, streaks running down from above.
		float damp = 1.0 - smoothstep(0.0, 0.5 + 0.5 * n_lo, y);
		float streak_n = texture(detail_tex, vec2(uv.x * 0.9, y * 0.035)).r;
		float streak = smoothstep(0.56, 0.8, streak_n) * smoothstep(0.4, 2.6, y + n_lo);
		float top = smoothstep(2.3, 3.2, y) * 0.35;
		col *= 1.0 - damp * 0.55 - streak * 0.45 - top;
		r = mix(r, 0.4, damp * 0.4 * (0.4 + wetness));
	}

	vec3 wn = normalize(n + (tx * nm.x + bx * nm.y) * bump_k * 0.55);
	NORMAL = normalize(mat3(VIEW_MATRIX) * wn);
	ALBEDO = col;
	ROUGHNESS = clamp(r, 0.03, 1.0);
	METALLIC = clamp(m, 0.0, 1.0);
	AO = clamp(ao, 0.0, 1.0);
	AO_LIGHT_AFFECT = 0.6;
}
