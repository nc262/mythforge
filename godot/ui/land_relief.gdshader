shader_type canvas_item;
// WILD COUNTRY, PAINTED: ground lit from the upper left, sea that deepens, and
// waterlines round the coast. Same height field the pins and roads use.
//
// Two readings of it on purpose. The COAST uses an interpolating filter, so a
// harbour never ends up drawn in water; the LIGHT uses a B-spline, because any
// filter that passes through the samples prints the 96x64 grid as plaid.

uniform sampler2D height_tex : filter_linear, repeat_disable;
uniform sampler2D shore_tex : filter_linear, repeat_disable;   // cells from land, water only
uniform float sea_level = 0.5;
uniform float land_band = 0.25;
uniform float relief = 1.0;
uniform float aspect = 1.6;
uniform vec4 c_low : source_color;
uniform vec4 c_mid : source_color;
uniform vec4 c_high : source_color;
uniform vec4 c_shallow : source_color;
uniform vec4 c_deep : source_color;
uniform vec4 c_ink : source_color;
uniform int region_n = 0;
uniform vec2 region_at[32];   // the known places
uniform int region_of[32];    // and the region each belongs to

float h21(vec2 p) { p = fract(p * vec2(233.34, 851.73)); p += dot(p, p + 23.45); return fract(p.x * p.y); }
float vn(vec2 p) {
	vec2 i = floor(p), f = fract(p);
	f = f * f * f * (f * (f * 6.0 - 15.0) + 10.0);
	return mix(mix(h21(i), h21(i + vec2(1, 0)), f.x), mix(h21(i + vec2(0, 1)), h21(i + vec2(1, 1)), f.x), f.y);
}
float fbm(vec2 p) {
	float v = 0.0, a = 0.5;
	for (int i = 0; i < 4; i++) { v += a * vn(p); p = mat2(vec2(1.6, 1.2), vec2(-1.2, 1.6)) * p; a *= 0.5; }
	return v;
}
float spline(sampler2D t, vec2 uv) {
	vec2 ts = vec2(textureSize(t, 0));
	vec2 p = uv * ts - 0.5, i = floor(p), f = p - i, f2 = f * f, f3 = f2 * f;
	vec2 w0 = (1.0 - f) * (1.0 - f) * (1.0 - f) / 6.0, w1 = (4.0 - 6.0 * f2 + 3.0 * f3) / 6.0;
	vec2 w2 = (1.0 + 3.0 * f + 3.0 * f2 - 3.0 * f3) / 6.0, w3 = f3 / 6.0;
	vec2 g0 = w0 + w1, g1 = w2 + w3;
	vec2 a = (i - 0.5 + w1 / g0) / ts, b = (i + 1.5 + w3 / g1) / ts;
	return g0.y * (g0.x * texture(t, a).r + g1.x * texture(t, vec2(b.x, a.y)).r)
		+ g1.y * (g0.x * texture(t, vec2(a.x, b.y)).r + g1.x * texture(t, b).r);
}
float exact(vec2 uv) {
	vec2 ts = vec2(textureSize(height_tex, 0)), t = uv * ts - 0.5, i = floor(t), f = fract(t);
	f = f * f * (3.0 - 2.0 * f);
	return texture(height_tex, (i + 0.5 + f) / ts).r;
}
// Height above the sea in units of this world's own land, so a flat world and an
// alpine one are lit alike.
float lit_h(vec2 uv) {
	float b = (spline(height_tex, uv) - sea_level) / land_band;
	float r = 1.0 - abs(2.0 * fbm(uv * vec2(24.0 * aspect, 24.0) + 0.6 * vn(uv * 9.0)) - 1.0);
	return b + smoothstep(0.15, 0.75, b) * (r - 0.6) * 0.26 * relief;
}

void fragment() {
	vec2 e = vec2(1.0 / 96.0, 1.0 / 64.0) * 0.25;
	float h = lit_h(UV);
	vec2 g = vec2(lit_h(UV + vec2(e.x, 0)) - lit_h(UV - vec2(e.x, 0)),
		lit_h(UV + vec2(0, e.y)) - lit_h(UV - vec2(0, e.y))) / 0.5;
	float land = exact(UV) + (fbm(UV * 40.0) - 0.47) * 0.05 * land_band - sea_level;
	float grain = fbm(UV * vec2(aspect, 1.0) * 9.0);
	float fibre = vn(UV * vec2(aspect, 1.0) * 420.0);
	vec3 col;
	if (land > 0.0) {
		vec3 n = normalize(vec3(-g * 3.4 * relief, 1.0));
		float light = 0.7 * max(dot(n, normalize(vec3(-1.0, -1.2, 1.3))), 0.0)
			+ 0.3 * max(dot(n, normalize(vec3(-1.0, 0.3, 1.5))), 0.0);
		col = mix(c_low.rgb, c_mid.rgb, smoothstep(0.12, 0.45, h + (grain - 0.5) * 0.25));
		col = mix(col, c_high.rgb, smoothstep(0.50, 0.85, h));
		col *= 0.94 + 0.12 * grain;
		// Warm where the light falls, cool where it does not; stronger with
		// height, so the lowlands stay quiet under the names.
		float k = (light - 0.72) * mix(0.75, 1.7, smoothstep(0.05, 0.6, h));
		col = k > 0.0 ? mix(col, vec3(1.0, 0.97, 0.86), min(k, 0.45)) : mix(col, col * vec3(0.40, 0.42, 0.58), min(-k * 1.25, 0.72));
		if (region_n > 1) {
			float d1 = 1e9, d2 = 1e9;
			int best = 0;
			vec2 bend = vec2(fbm(UV * 6.5), fbm(UV * 6.5 + 37.1)) * 0.09;
			for (int i = 0; i < 32; i++) {
				if (i >= region_n) { break; }
				float d = distance(UV + bend, region_at[i] + 0.045);
				if (d < d1) {
					if (region_of[i] != region_of[best]) { d2 = d1; }
					d1 = d; best = i;
				} else if (d < d2 && region_of[i] != region_of[best]) { d2 = d; }
			}
			// A border is a soft ribbon with a dashed heart, not a flat fill.
			float seam = d2 - d1;
			float dash = step(0.42, fract(distance(UV, region_at[best]) * 110.0));
			col = mix(col, c_ink.rgb, 0.13 * smoothstep(0.022, 0.0, seam));
			col = mix(col, c_ink.rgb, 0.55 * dash * (1.0 - smoothstep(0.0, max(fwidth(seam) * 2.6, 0.00001), seam)));
		}
	} else {
		float d = max(spline(shore_tex, UV) - 0.35, 0.0);
		col = mix(c_shallow.rgb, c_deep.rgb, smoothstep(0.0, 7.0, d + (grain - 0.5) * 1.6));
		col *= 0.95 + 0.10 * vn(vec2(UV.x * 30.0 * aspect, UV.y * 130.0));
		// Waterlines: each gap 1.3 times the last, fainter as they go out.
		float b = log(1.0 + 0.3 * d / 0.42) / log(1.3);
		float line = 1.0 - smoothstep(0.0, max(fwidth(b) * 1.1, 0.03), abs(fract(b + 0.5) - 0.5));
		col = mix(col, c_ink.rgb, line * 0.42 * smoothstep(5.6, 0.6, b) * step(0.5, b));
		// The land's shadow on the water, so the coast stands up from it.
		col *= 1.0 - 0.22 * smoothstep(1.1, 0.0, d);
	}
	float edge = fwidth(land) * 1.8;
	col = mix(c_ink.rgb, col, smoothstep(0.0, max(edge, 0.0001), abs(land)));
	col *= 0.975 + 0.05 * fibre;
	vec2 v = abs(UV - 0.5) * 2.0;
	col *= 1.0 - 0.30 * pow(max(v.x, v.y), 5.0);
	COLOR = vec4(col, 1.0);
}
