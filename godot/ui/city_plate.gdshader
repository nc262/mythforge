shader_type canvas_item;
// THE CITY'S BUILDINGS, one mesh. Colour is not colour here, it is data:
// r = face shade, g = district / 8, b = building seed. Walls carry UV in WINDOWS
// (x along the wall, y floors up from the street); roofs carry UV.x < 0.

// seed above 0.96 is a landmark: brighter glass, a lit crown.
uniform vec4 stone : source_color = vec4(0.055, 0.075, 0.13, 1.0);
uniform vec4 lamp[8] : source_color;
uniform float lit[8];          // 1 = the player knows this district; 0 = blacked out

float hash21(vec2 p) {
	p = fract(p * vec2(233.34, 851.73));
	p += dot(p, p + 23.45);
	return fract(p.x * p.y);
}

void fragment() {
	int d = int(COLOR.g * 8.0 + 0.5);
	float shade = COLOR.r;
	float seed = COLOR.b;
	vec3 glow = lamp[d].rgb;
	float on = lit[d];
	vec3 col = stone.rgb * (0.45 + shade * 1.5);
	if (UV.x >= 0.0) {
		vec2 cell = floor(UV);
		vec2 f = fract(UV);
		float dens = 0.10 + 0.34 * fract(seed * 17.3);
		float h = hash21(cell + seed * 91.7);
		float w = step(1.0 - dens, h) * step(0.18, f.x) * step(f.x, 0.82) * step(0.25, f.y) * step(f.y, 0.80);
		// Windows smaller than a pixel become their own average, or they crawl.
		float fine = clamp(1.6 - max(fwidth(UV.x), fwidth(UV.y)) * 2.0, 0.0, 1.0);
		w = mix(dens * 0.35, w, fine);
		vec3 pane = mix(glow, vec3(1.0, 0.92, 0.78), 0.55 * fract(h * 7.7));
		col += pane * w * (0.35 + 0.75 * shade) * mix(0.05, 1.0, on);
		// Street light climbs the first floors and fades: this is what lifts the
		// towers out of the ground and separates one row from the next.
		col += glow * exp(-UV.y * 0.55) * 0.30 * mix(0.10, 1.0, on);
	} else {
		float sign_ = step(0.94, fract(seed * 5.3));
		col += glow * sign_ * 0.28 * on;
		col += glow * 0.035 * on;
	}
	if (seed > 0.96) { col = col * 1.25 + glow * (UV.x < 0.0 ? 0.55 : 0.10); }
	COLOR = vec4(mix(col * 0.55, col, mix(0.35, 1.0, on)), 1.0);
}
