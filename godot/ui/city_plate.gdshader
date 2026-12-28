shader_type canvas_item;
// THE CITY'S BUILDINGS, one mesh. Colour is not colour here, it is data:
// r = face shade, g = district / 8, b = building seed. Walls carry UV in WINDOWS
// (x along the wall, y floors up from the street); roofs carry UV.x < 0.

// seed above 0.96 is a landmark: brighter glass, a lit crown.
uniform vec4 stone : source_color = vec4(0.055, 0.075, 0.13, 1.0);
uniform float night = 1.0;     // 1 a lit city in the dark; 0 painted walls and roofs
uniform float lamp_rate = 0.1; // by day: how many windows have a lamp behind them
uniform vec4 wall_a : source_color = vec4(0.9, 0.85, 0.75, 1.0);
uniform vec4 wall_b : source_color = vec4(0.7, 0.6, 0.5, 1.0);
uniform vec4 yard : source_color = vec4(0.6, 0.7, 0.45, 1.0);
uniform vec4 street : source_color = vec4(0.8, 0.78, 0.72, 1.0);
uniform vec4 lamp[8] : source_color;   // by day these are the roofs
uniform float lit[8];          // 1 = the player knows this district; 0 = blacked out

float hash21(vec2 p) {
	p = fract(p * vec2(233.34, 851.73));
	p += dot(p, p + 23.45);
	return fract(p.x * p.y);
}

vec3 painted(int d, float shade, float seed, float kind, vec2 uv) {
	if (kind < 0.12) { return mix(street.rgb, vec3(0.93, 0.90, 0.84), shade); }              // smoke
	if (kind < 0.38) { return street.rgb * 1.10; }                                           // paving
	if (kind < 0.62) { return yard.rgb * (0.46 + 0.86 * shade); }                            // grass and trees
	if (uv.x < 0.0) {
		vec3 roof = lamp[d].rgb * (0.84 + 0.30 * fract(seed * 23.7));
		return mix(roof, roof.gbr, 0.10 * fract(seed * 5.1)) * (0.44 + 0.92 * shade);
	}
	vec3 wall = mix(wall_a.rgb, wall_b.rgb, fract(seed * 7.9)) * (0.50 + 1.16 * shade);
	vec2 f = fract(uv);
	float h = hash21(floor(uv) + seed * 91.7);
	float pane = step(0.30, h) * step(0.24, f.x) * step(f.x, 0.76) * step(0.28, f.y) * step(f.y, 0.78);
	pane *= clamp(1.6 - max(fwidth(uv.x), fwidth(uv.y)) * 2.0, 0.0, 1.0);
	vec3 glass = h > 1.0 - lamp_rate ? vec3(1.0, 0.78, 0.42) : wall * 0.52;
	return mix(wall, glass, pane) * (1.0 - 0.16 * exp(-uv.y * 1.4));
}

void fragment() {
	int d = int(COLOR.g * 8.0 + 0.5);
	float shade = COLOR.r;
	float seed = COLOR.b;
	vec3 glow = lamp[d].rgb;
	float on = lit[d];
	if (night < 0.5) {
		vec3 day = painted(d, shade, seed, COLOR.a, UV);
		if (seed > 0.96) { day = min(day * 1.16, vec3(1.0)); }
		// A part of town you have not found yet is there, but nobody coloured it.
		float grey = dot(day, vec3(0.30, 0.59, 0.11));
		COLOR = vec4(mix(mix(vec3(grey), street.rgb, 0.45), day, mix(0.12, 1.0, on)), 1.0);
	} else {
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
}
